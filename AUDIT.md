# Phase 0 Audit — `p2p_rooms` & `quran_meeting` Meeting Feature

> **Scope & Status:** Read-only audit prior to refactoring. No code was modified in Phase 0.  
> **Package under audit:** `packages/p2p_rooms` (consuming app in `lib/meeting/`).  
> **Target cap & platforms per brief:** Android (minSdk 23) and iOS 15+, max 4 participants in mesh mode.

---

## 1. Current End-to-End Call Flow (`file:line`)

### Host Flow (`createRoom`)
1. UI lobby submits `displayName`, `audioEnabled`, `videoEnabled` -> `MeetingView._join` (`lib/meeting/views/meeting_view.dart:114`) -> `MeetingController.joinOrStart` (`lib/meeting/meeting_controller.dart:120`).
2. `MeetingController` initializes `localRenderer` (`lib/meeting/meeting_controller.dart:129`) and calls `P2PMeetingService.connect` (`lib/meeting/services/p2p_meeting_service.dart:66`).
3. `P2PMeetingService.connect`:
   - Syncs remote relay/ICE config (`lib/meeting/services/p2p_meeting_service.dart:74` -> `MeetingIceConfigManager.syncRemoteConfig` at `lib/meeting/services/meeting_ice_config_manager.dart:92`).
   - Instantiates `NostrSignalingAdapter` with derived 32-byte room secret (`lib/meeting/services/p2p_meeting_service.dart:21, 77`).
   - Calls `P2PRooms.initialize` (`lib/meeting/services/p2p_meeting_service.dart:87`) -> resolves `IceServerProvider`s (`packages/p2p_rooms/lib/src/api/p2p_rooms.dart:54`).
   - Calls `P2PRooms.createRoom` (`lib/meeting/services/p2p_meeting_service.dart:113`) -> `Room.createAsHost` (`packages/p2p_rooms/lib/src/room/room.dart:360`).
4. `Room.createAsHost`:
   - Connects signaling (`NostrSignalingAdapter.connect` at `packages/p2p_rooms/lib/src/signaling/nostr/nostr_signaling_adapter.dart:122`).
   - Starts `_heartbeat` timer (`packages/p2p_rooms/lib/src/room/room.dart:370` -> `_startHeartbeat` at `1919`).
   - Calls `_startInitialMedia` (`packages/p2p_rooms/lib/src/room/room.dart:437`), acquiring audio/video tracks via `MediaController`.

### Guest Join & Peer Handshake (`joinRoom` -> `_onOffer`)
1. Guest calls `P2PRooms.joinRoom` -> `Room.joinAsGuest` (`packages/p2p_rooms/lib/src/room/room.dart:380`).
2. Guest creates `PeerLink` (`initiator: true`) to `hostId` (`room.dart:828`) -> `_createLink` -> `PeerLink.open` (`packages/p2p_rooms/lib/src/peer/peer_link.dart:288`).
3. `PeerLink._open` (`peer_link.dart:305`) calls `createPeerConnection(ice.toRtcConfiguration())` (`306`) and creates 3 negotiated `RTCDataChannel`s: `p2p.ctl` (id 0), `p2p.rel` (id 1), `p2p.unrel` (id 2) (`318-321`).
4. Guest publishes local tracks (`room.dart:834` -> `_publishTracksTo` at `1782`) and calls `link.start()` (`835`) -> `negotiate()` -> `_sendOffer()` (`peer_link.dart:381`) attaching `join: {name, meta}` (`room.dart:845`).
5. Host receives offer in `Room._onOffer` (`room.dart:607`):
   - Admits guest (`_admit` at `624`), emitting `ParticipantJoined`.
   - Creates `PeerLink` (`initiator: false`, `638`), sets `ParticipantConnectionState.connecting` (`640`), publishes host tracks (`641`), and calls `link.handleOffer(sdp)` (`645` -> `peer_link.dart:409`).
   - `handleOffer` calls `setRemoteDescription`, flushes buffered ICE candidates, calls `createAnswer` + `setLocalDescription`, and emits `SignalKind.answer` (`peer_link.dart:412-429`).
6. When `p2p.ctl` opens (`peer_link.dart:620`), `Room._afterControlOpen` (`room.dart:998`) sends `welcome` + roster (`1004`), `media` state (`1010`), `SecurityCodeAvailable` (`1011`), and notifies extensions (`1017`).

---

## 2. Resource Allocation & Release Inventory

| Resource | Creation (`file:line`) | Release (`file:line`) | Gap / Leak Risk |
| --- | --- | --- | --- |
| `RTCPeerConnection` | `PeerLink._open` (`peer_link.dart:306`) | `PeerLink.close` (`peer_link.dart:919, 923`) | Called from `Room._rebuild` (`room.dart:967`), `_removeMember`, `Room.close`. Data channels (`_control`, `_reliable`, `_unreliable`) have callbacks cleared (`904-908`) but are **not** explicitly closed (`channel.close()`) before `_pc.close()`. |
| `MediaStream` (local) | `MediaController._ensureStream` (`media_controller.dart:412`), `_capture` (`428`) | `MediaController.dispose` (`media_controller.dart:455`), `_release` (`438`) | On `MediaController.stopVideo()` (`281`), `_stream.removeTrack` + `track.stop()` + `captured.dispose()`, **but** `NotificationService.stopScreenShareForegroundService` is only on `RoomClosed`/`RoomLeft`/`ScreenShareStopped`, not on Android camera-only backgrounding. |
| `MediaStream` (owned remote) | `PeerLink._attachRemoteTrack` (`peer_link.dart:609`) | `PeerLink.close` (`peer_link.dart:915`) | Safe if `PeerLink.close` runs; if `onTrack` fires concurrently with `close()`, `_closed` check at `603` guards post-close, though `createLocalMediaStream` is async so a race exists between `609` and `910`. |
| `MediaStream` (screen) | `MediaController.startScreenCapture` (`media_controller.dart:205`) | `MediaController.stopScreenCapture` (`242`) | If `track.onEnded` fires (`231`), `_ended.complete()`, **but** `ScreenShareService` must observe `ended` and call `_unpublishScreen`; if app is backgrounded or killed on Android 14+, OS stops `MediaProjection` externally. |
| `RTCVideoRenderer` (local) | `MeetingController.localRenderer` field (`meeting_controller.dart:41`), `.initialize()` (`129`) | `MeetingController.close` (`878`) | If `joinOrStart` throws before `_phase == connected` and caller doesn't call `close()`, `localRenderer` stays initialized until `dispose()`. |
| `RTCVideoRenderer` (remote & screen) | `MeetingController._onRoomEvent` (`meeting_controller.dart:296`), `_setScreenRenderer` (`274`) | `ParticipantLeft` (`306-311`), `ScreenShareStopped` (`320`), `MeetingController.close` (`880-889`) | Reconciled in `close()`, `ParticipantLeft`, `ScreenShareStopped`. |
| `WebSocketChannel` (Nostr signaling) | `NostrSignalingAdapter._connectRelay` (`nostr_signaling_adapter.dart:162`) | `NostrSignalingAdapter.disconnect` (`236`) | Each `_RelayLink` cancels subscription + closes sink. |
| `WebSocketChannel` (WS signaling / LAN) | `WebSocketSignalingAdapter.connect` (`websocket_signaling_adapter.dart:58`), `LocalNetworkSignalingAdapter` (`local_network_signaling_adapter_io.dart:80, 146`) | `disconnect()` / `close()` | `RelayHub` (`relay_hub.dart:61-86`) is an in-process `HttpServer` + `WebSocket`s; closed in `LocalNetworkSignalingAdapter.disconnect`. |
| `Timer` | `Room._heartbeat` (`room.dart:1921`), `member.graceTimer` (`877`), `NostrSignalingAdapter._epochTimer` & `_sweepTimer`, `RelayPool._keepAlive` (`relay_pool.dart:308`), `MeetingController._waitRetryTimer` (`meeting_controller.dart:227`) | `Room.close` (`2042`), `MeetingController.close` (`871`), `NostrSignalingAdapter.disconnect` | `member.graceTimer` is cancelled on `LinkStatus.connected`/`failed`, and on `_removeMember` if cleared; if `Room.close` runs while `graceTimer` is armed, `_stale` guards callback, though explicit cancel in `Room.close` is cleaner. |
| Foreground Service (Android) | `NotificationService.startScreenShareForegroundService` (`lib/core/services/notification_service.dart` / `meeting_controller.dart:608, 633`) | `NotificationService.stopScreenShareForegroundService` (`meeting_controller.dart:326, 331, 610, 636`) | **Gap:** Foreground service is only started for screen sharing, **not** for audio-only / camera background continuation; Android 14+ requires `FOREGROUND_SERVICE_MICROPHONE` / `CAMERA` / `MEDIA_PROJECTION` alignment and `MediaProjection.onStop` handling. |

---

## 3. Real State Model & Stuck States

- **Multiple overlapping state layers:**
  1. `RoomState` (`packages/p2p_rooms/lib/src/models/enums.dart`): `idle`, `connecting`, `open`, `closing`, `closed`.
  2. `RoomConnectionState`: `disconnected`, `connecting`, `connected`, `reconnecting`.
  3. `ParticipantConnectionState`: `idle`, `connecting`, `connected`, `reconnecting`, `failed`.
  4. `LinkStatus` (`peer_link.dart`): `connecting`, `connected`, `disconnected`, `failed`, `closed`.
  5. `MeetingPhase` (`meeting_controller.dart:49`): `connecting`, `waitingForHost`, `connected`, `ended`, `failed`.
  6. Ad-hoc booleans: `_audioMuted`, `_isChatOpen`, `_isInteractiveMushafOpen`, `_isMushafFullScreen`, `_isMushafTwoPage`, `member.recovering`, `member.everConnected`, `member.pendingWelcome`, `_negotiating`, `_negotiateAgain`, `_controlOpen`, `_remoteDescriptionSet`.
- **Stuck / deceptive UI states:**
  1. **No explicit `degraded` state:** If signaling relays drop mid-call while WebRTC media is still flowing, `RoomConnectionState` stays `connected` with no signaling-offline indicator, or if one peer is `reconnecting`, `Room._updateAggregate` (`room.dart:1968`) flips the **entire room** to `RoomConnectionState.reconnecting` ("جاري إعادة الاتصال"), masking healthy peers.
  2. **"Connected but no video" / frozen last frame (`CHANGES.md:101-106`):** Turning camera off mid-call or losing capture removes the track in state, but the Windows/native `RTCVideoRenderer` can retain the last decoded frame unless `srcObject` is cleared and renderer surface is torn down/reset.
  3. **Mid-meeting camera enable stall (`room.dart:1698-1768`):** Fixed partially in recent commit by emitting `VideoStateChanged` before `_publishTrackToAll`, but still relies on full SDP renegotiation (`addTrack` + `requestNegotiation`) instead of pre-allocated transceivers + `replaceTrack`.
  4. **Reconnecting loop when responder (`room.dart:929-942`):** Previously responder did nothing in `_recover`; now sends `renego` on attempt 1 and rebuilds if `member.order < _self.order`, but if `member.order > _self.order` and initiator is unreachable, responder can still loop until `maxAttempts` (12 * 25s = ~5 minutes).

---

## 4. Signaling Audit

- **Default production transport:** `NostrSignalingAdapter` (`nostr_signaling_adapter.dart:33`) over `wss://` Nostr relays (`MeetingIceConfigManager.defaultRelays`: `quran-maglis.recitequrankarem.workers.dev`, `relay.damus.io`, `relay.primal.net`, `relay.snort.social`).
- **Message envelope & encryption:** Ephemeral Nostr `kind: 20000` events; payload encrypted with AES-256-GCM under key derived from `(meeting.id, meeting.effectivePassword)` (`p2p_meeting_service.dart:21`); `t` tag is an HMAC rotating every 15 minutes (`_epochTimer`).
- **Ordering & deduplication:** Deduplicates by Nostr event ID (`_seen` map), **not** by a monotonic per-sender `seq` counter inside SDP signaling. A late `offer`/`answer` arriving out of order across multiple relays is only filtered by integer `generation` (`room.dart:642`), not per-SDP sequence.
- **Reconnect & mid-call socket death:** `NostrSignalingAdapter` reconnects per relay using `RetryPolicy(maxAttempts: 8)`. Because Nostr `kind: 20000` is ephemeral (not stored), any offer/answer/ICE sent while all relays are briefly down is lost until the next retry/re-offer; media continues flowing over existing WebRTC `PeerConnection`s, though the UI has no dedicated "signaling offline" banner.

---

## 5. ICE Configuration & Hardcoded Credentials

- **Shipped defaults (`lib/meeting/services/meeting_ice_config_manager.dart:32-68`):**
  - 5 STUN servers (`stun.l.google.com:19302`, `stun1.l.google.com:19302`, `stun.cloudflare.com:3478`, `stun.relay.metered.ca:80`, `free.expressturn.com:3478`).
  - **Hardcoded static TURN credentials in source:**
    - `turn:global.relay.metered.ca:80`, `:80?transport=tcp`, `:443`, `turns:global.relay.metered.ca:443?transport=tcp` (`username: 44f9116bb80fac8c92b6bd6c`, `credential: YunizT++uS0H1GRg`) at `meeting_ice_config_manager.dart:39-57`.
    - `turn:free.expressturn.com:3478`, `?transport=tcp` (`username: 000000002109057653`, `credential: mtGI2hInpxcwhvd4+cP1mdqXcSo=`) at `meeting_ice_config_manager.dart:59-67`.
  - Remote config fetch from `quran-maglis.recitequrankarem.workers.dev/config` + `Recite-Quran/Natlu` GitHub/jsDelivr URLs (`70-74`).
- **Build-time override:** `P2PMeetingService` (`p2p_meeting_service.dart:11-55`) supports `--dart-define=TURN_USER / TURN_PASS / TURN_URL / TURN_PROVIDER` and `kIceCredentialsUrl`.

---

## 6. Public API & Consumers

- **Entry point:** `packages/p2p_rooms/lib/p2p_rooms.dart` (re-exports `P2PRooms`, `Room`, `P2PConfig`, `IceConfig`, `MediaConfig`, `MediaBackend`, `MediaCapture`, `ScreenShareService`, `RemoteControlService`, `AnnotationService`, `RoomExtension`, `NostrSignalingAdapter`, `WebSocketSignalingAdapter`, `LocalNetworkSignalingAdapter`, `ManualSignalingAdapter`, `ChatService`, `RelayPool`, `FileTransfer`, `RoomEvent`s, `ParticipantInfo`, `RoomInfo`).
- **App consumers (`lib/meeting/`):**
  - `lib/meeting/services/p2p_meeting_service.dart`
  - `lib/meeting/services/meeting_ice_config_manager.dart`
  - `lib/meeting/services/meeting_chat_extension.dart`
  - `lib/meeting/meeting_controller.dart`
  - `lib/meeting/meeting_session.dart`
  - `lib/meeting/views/widgets/{meeting_participants_panel, meeting_top_bar, meeting_video_grid, participant_video_tile}.dart`

---

## 7. Defect Ledger

| # | Symptom | Root Cause | Location | Test That Catches It |
| --- | --- | --- | --- | --- |
| 1 | Hardcoded static TURN credentials in git | Public/static Metered & ExpressTURN creds committed in `defaultIceServerMaps` | `lib/meeting/services/meeting_ice_config_manager.dart:38-67` | Secret scan / config seam test asserting no static credentials in release config |
| 2 | Camera toggle causes full SDP renegotiation | `clearLocalTrack` calls `removeTrack` + `requestNegotiation` instead of `track.enabled = false` / `replaceTrack` | `packages/p2p_rooms/lib/src/room/room.dart:1708, 1775` | Unit test asserting `switchCamera` and `mute`/video-disable trigger 0 `createOffer` calls |
| 3 | Data channels not explicitly closed on teardown | `PeerLink.close` nulls handlers (`904-908`) without calling `channel.close()` before `_pc.close()` | `packages/p2p_rooms/lib/src/peer/peer_link.dart:904-924` | Teardown order unit test asserting `channel.close()` -> `pc.close()` -> `pc.dispose()` |
| 4 | Glare resolution depends on host-assigned `order` instead of deterministic ID | Uses `member.order < _self.order` + drops offers; order is unknown before `welcome` | `packages/p2p_rooms/lib/src/room/room.dart:629, 936` | Simultaneous-offer glare test across 3–4 peers |
| 5 | No `seq`-based SDP rollback protection | SDP messages checked only by `generation`, not monotonic `seq` per sender | `packages/p2p_rooms/lib/src/room/room.dart:607-646` | Out-of-order / duplicate `offer`/`answer` signaling unit test |
| 6 | No `degraded` state or signaling-offline indicator | `RoomConnectionState` lacks `degraded`; signaling drop is invisible to UI | `packages/p2p_rooms/lib/src/models/enums.dart:43`, `room.dart:1959` | Signaling-killed-30s state transition test |
| 7 | `audio_session` not configured before capture | `MediaController` captures audio without `audio_session` `voiceCommunication` setup | `packages/p2p_rooms/lib/src/media/media_controller.dart:249` | iOS audio-route / Bluetooth connect-disconnect integration test |
| 8 | Android foreground service missing mic/camera & `MediaProjection.onStop` handling | Only screen share starts FGS; no `onStop` projection release or audio-only background FGS | `lib/meeting/meeting_controller.dart:608-636`, `notification_service.dart` | Screen-share 10x start/stop + system-chip stop integration test |
| 9 | Mesh cap set to `12` instead of `4` | `maxParticipants: 12` in `p2p_meeting_service.dart:117` exceeds mobile uplink budget | `lib/meeting/services/p2p_meeting_service.dart:117` | Room cap enforcement test rejecting 5th participant in mesh mode |
| 10 | `getStats()` lacks `qualityLimitationReason` & typed bandwidth snapshot | `PeerLink.stats()` only reads `candidate-pair` and `inbound-rtp` | `packages/p2p_rooms/lib/src/peer/peer_link.dart:835-858` | Stats snapshot unit test verifying `outbound-rtp.qualityLimitationReason` |

---

## 8. Mobile & Low-End Android Risks (with Uplink Arithmetic)

1. **Uplink bandwidth exhaustion in Mesh (`N` participants = `N - 1` uploads):**
   - At **4 participants** (`4 - 1 = 3` uploads): at `640x360 @ 24 fps` (~`450 kbps` video + `48 kbps` audio = `~500 kbps` per peer), each phone uploads **~1.5 Mbps** continuously and downloads **~1.5 Mbps** (manageable on 4G/Wi-Fi).
   - At **8 participants** (`8 - 1 = 7` uploads): the same stream costs **~3.5 Mbps** sustained uplink plus 7 hardware/software encode/decode pipelines — causing thermal throttling, frame drops, and ICE disconnects on 2 GB RAM Android devices and congested cellular uplinks.
   - At `maxParticipants: 12` (currently configured), `11` uploads (~5.5 Mbps) will collapse mobile calls. Enforcing a **hard cap of 4** in `MeetingRoom` (and requiring `MeetingTransport` SFU for >4) is mandatory.
2. **iOS audio routing & backgrounding:** Without `audio_session` (`voiceCommunication`) configured prior to `getUserMedia`, iOS can lock onto the wrong audio category, causing quiet earpiece routing or silent Bluetooth handoff.
3. **Android 14+ `MediaProjection` & background capture:** Android 14+ kills or blanks camera/screen capture in background without `FOREGROUND_SERVICE_MICROPHONE` / `CAMERA` / `MEDIA_PROJECTION` and `MediaProjection.onStop` cleanup.
4. **Release logging & privacy:** Current `MeetingController._addLog` logs connection events without a compile-time release redaction guard for room codes/peer IDs.

---

## Proposed Plan (Waiting for Gate 0 Approval)

1. **Phase 1:** Introduce `lib/meeting.dart` + `lib/src/signaling/`, `lib/src/rtc/`, `lib/src/room/` (preserving `p2p_rooms.dart` exports for source compatibility), deterministic lexicographical initiator policy, monotonic `seq` envelope, `degraded` state, 1:1 call, and strict teardown order test.
2. **Phase 2:** Enforce mesh cap = 4 in `MeetingRoom`, adaptive constraints (`1280x720@30` 1:1 Wi-Fi -> `640x360@24` for 3–4 or cellular), participant grid UI.
3. **Phase 3:** `audio_session` + `audio_router.dart` (speaker/earpiece/Bluetooth), `replaceTrack` camera switch, control-channel mute sync.
4. **Phase 4:** Android `MediaProjection` foreground service + `onStop` handling; disabled iOS screen share button with clear explanation (separate milestone for ReplayKit extension).
5. **Phase 5:** `stats_sampler.dart` (`qualityLimitationReason`, RTT, loss, candidate type), `connectivity_plus` 5 s handover grace, `wakelock_plus`, 30-min soak & fault-injection matrix.
6. **Phase 6:** `MeetingTransport` SFU adapter (only if you request >4 participants).
7. **Phase 7:** Release hardening (no static TURN creds, `ARCHITECTURE.md`, `PROTOCOL.md`, `TESTPLAN.md`, `CHANGELOG.md`, `example/`, `dartdoc`, `flutter analyze --fatal-infos`).

**Gate 0:** Please review `AUDIT.md` and approve before I begin Phase 1 code changes.

