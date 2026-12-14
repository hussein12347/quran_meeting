# Architecture — `p2p_rooms` Meeting Engine (`package:p2p_rooms/meeting.dart`)

## 1. Layering & Dependency Rules

```
packages/p2p_rooms/lib/
  meeting.dart                 # Single public entry point for the restructured meeting engine
  src/
    signaling/
      signaling_codec.dart     # Versioned (v: 1) sealed envelopes, 128-bit base32 room codes, SHA-256 topic hash
      signaling_client.dart    # MeetingSignaling interface, JoinTokenProvider seam, debugNoOpJoinToken
      ws_signaling_client.dart # Multi-endpoint WebSocket transport, 15s heartbeat, jittered backoff, hello resume
    rtc/
      rtc_config.dart          # Ordered Google + Cloudflare STUN, TurnCredentialSource seam, unified-plan/max-bundle
      initiator_policy.dart    # Deterministic lexicographical participantId tie-breaker (glare-free)
      meeting_peer_link.dart   # 1 RTCPeerConnection per peer, trickle ICE, seq guard, meeting-control DC, strict teardown
      stats_sampler.dart       # Periodic getStats() -> PeerStatsSnapshot + MeetingQualityGate
    media/
      local_media.dart         # LocalMediaConfig, 1280x720@30 (1:1) -> 640x360@24 (3+ / cellular), mute-by-disable
      audio_router.dart        # iOS voiceChat session config, speaker/earpiece/wired/Bluetooth routing
      screen_share.dart        # Android MediaProjection + FGS + onStop; iOS disabled with ReplayKit milestone explanation
    room/
      meeting_room.dart        # Explicit 9-state MeetingRoom state machine, constructor-injected, cap=4 enforced
      participant.dart         # Immutable MeetingParticipant snapshot
      meeting_event.dart       # Sealed MeetingEvent stream consumed by UI
    topology/
      meeting_transport.dart   # MeetingTransport seam (MeshMeetingTransport today, SFU later)
    ui/
      meeting_v2_stage.dart    # State-stream-driven stage widget (never calls createOffer/getUserMedia/close)
```

- **Isolation rule:** `src/room`, `src/signaling`, and `src/rtc` import only `dart:*`, `flutter_webrtc`, `package:flutter/foundation.dart`, `web_socket_channel`, and `crypto` — zero widgets or `BuildContext`.
- **No global singletons:** `MeetingRoom` receives `MeetingSignaling`, `MeetingPeerLinkFactory`, `LocalMedia`, `MeetingConfig`, optional `AudioRouter`, and optional `MeetingScreenShare` via its constructor.

## 2. Topology & Uplink Cap

- **Mesh (default, `MeshMeetingTransport(maxParticipants: 4)`):** Enforced inside `MeetingRoom` (never only in UI). At 4 participants, each device uploads 3 video/audio streams (`~1.5 Mbps` at `640x360@24` / `450 kbps`); a 5th participant is rejected unless an SFU `MeetingTransport` is configured.
- **SFU seam (`MeetingTransport`):** Prepared for future >4 participant expansion without changing `MeetingRoom` callers.

## 3. Security, Privacy & Encryption Model

- **Media encryption:** WebRTC enforces **DTLS-SRTP** hop-to-hop. In mesh mode (`<= 4` peers), media is peer-to-peer end-to-end encrypted between participants. If an SFU is added later, media is encrypted hop-to-hop to the SFU (not true E2EE) unless frame-level cryptors + key distribution are added.
- **Credentials & tokens:** Zero static TURN credentials exist in `RtcConfig`; `TurnCredentialSource` fetches short-lived credentials at runtime. `debugNoOpJoinToken` is guarded by `kDebugMode` and throws `StateError` in release builds.

## 4. External Dependencies & Attribution

- `flutter_webrtc` (`^1.7.0`): Native WebRTC peer connections, media capture, data channels, and `getStats()`.
- `web_socket_channel` (`^3.0.3`): Cross-platform WebSocket client for `WsSignalingClient`.
- `crypto` (`^3.0.3`): SHA-256 topic derivation for `(appId, roomCode)`.
- **Reference attribution:** Architectural concepts (signaling/media separation, `replaceTrack` swaps, stream metadata, ICE ladder, and `(appId, roomCode)` hashed topics) draw on **trystero** (`dmotz/trystero`, MIT). No AGPL-3.0 code was copied into this package.

## 5. Phase 6 SFU, Production Env, & iOS ReplayKit Seams

- **SFU topology (`SfuMeetingTransport` / `SfuSession`):** `MeetingRoom` supports `MeetingTopologyMode.sfu` behind `MeetingTransport`. When configured, `MeetingRoom` connects via `SfuSession`, publishes local audio/video/screen tracks once, and supports `>4` participants up to `SfuMeetingTransport.maxParticipants` without adding a hard third-party SFU SDK dependency to `p2p_rooms`. An SFU SDK (such as `livekit_client`) can be plugged into `SfuSessionFactory` in the host app.
- **Production environment seam (`MeetingEnvConfig`):** Reads `SIGNAL_URLS` / `SIGNAL_URL`, `SFU_URL`, `TURN_URL`, `TURN_USER`, `TURN_PASSWORD`, and `TOKEN_ENDPOINT` from `--dart-define` without hardcoding credentials. `resolveJoinTokenProvider()` refuses the debug no-op token in release builds (`kReleaseMode`) unless a real `JoinTokenProvider` is supplied.
- **Root app bridge (`lib/meeting/services/meeting_v2_service.dart`):** Connects the root `quran_meeting` app to `package:p2p_rooms/meeting.dart` via `MeetingV2Service` and `P2PMeetingService.createV2Room(...)` while preserving backwards compatibility with the legacy `Room` API.
- **iOS Screen Share (`iosReplayKitConfigured`):** Remains disabled by default on iOS with an explanatory message until a ReplayKit Broadcast Upload Extension target and App Group entitlement are added in Xcode (requires macOS + Xcode); once added, pass `iosReplayKitConfigured: true` to `WebRtcScreenSharePlatform` / `MeetingV2Service`.


