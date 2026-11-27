## 0.4.0

**Nothing here has been compiled or run; no platform or real relay is verified.**

Built after studying 0xchat-app (`0xchat-core`, `nostr-dart`): DMs are NIP-17
gift wraps (kind 1059) that relays store for offline recipients, fetched with
`#p` + `since` (3-day margin because wrap timestamps are randomized); groups
are a per-member fan-out of wraps; call/meeting signaling also travels wrapped.

- `ChatIdentity`, `RelayPool` (multi-relay, reconnect, NIP-42 auth, publish
  acks, one-shot queries), `Nip17GiftWrapper` (uses 0xchat's `nostr_core_dart`
  so wraps match the 0xchat format), `ChatService`.
- Offline: messages created offline sit as ready-made encrypted wraps in the
  `ChatStore` outbox and are published when a relay is reachable. Recipients
  fetch what they missed since their last sync. Statuses: queued, sent
  (relays accepted), failed (retry). No delivery/read receipts.
- Direct chats and groups (owner-controlled membership, up to 200 members).
- Inbox relays (kind 10050) are read for recipients and can be published.
- `MeetingLink`: a permanent link per pair/group (hash of the conversation,
  carries no secret). `MeetingService.open(link)` joins the live session or
  starts one; the live session invitation is announced through the encrypted
  chat, so only participants can join and offline members see it later.
- `MemoryChatStore` only; apps must implement `ChatStore` for persistence.
- New dependency: `nostr_core_dart` (git, pinned commit; pub.dev 1.0.1 conflicts with http ^1). Example app has a Chat screen.

## 0.3.0

**Nothing in this release has been compiled or run.** No platform is verified.

- Nostr signaling (`NostrSignalingAdapter`): ephemeral kind-20000 events,
  AES-256-GCM content under a key carried only in the invitation, rotating
  HMAC room tag, multi-relay with reconnect. Sanitized relay example in
  `server/nostr_worker/` (no credentials). Untested against real relays.
- ICE: `PublicStun` presets (Google and others, no credentials), `TurnServers`
  builders for ExpressTURN / Metered / custom (credentials always supplied by
  the app), `HttpIceServerProvider.metered`, `IceConfig.relayFallbackAfter`.
  A TURN relay is the only way to improve odds behind strict NATs; direct
  connectivity is never guaranteed.
- Join approval: `RoomOptions.requireApproval`; host receives `JoinRequested`
  with `approve()` / `deny()`.
- Screen sharing with host policy, content hints, optional audio, desktop
  source selection (`ScreenSources`), pause, multiple concurrent sharers.
- Remote control with explicit consent per participant, allow-list, revoke,
  rate limiting. The library cannot inject OS input: supply a
  `RemoteInputInjector`. Enforcement is cooperative.
- Annotations (strokes/laser) with sharer-granted permission.
- Extension API: `RoomExtension`, `Room.registerExtension`.
- DTLS-fingerprint security code (`Room.securityCode`) to detect signaling
  tampering when compared out of band.
- Platform notes: iOS screen capture needs a ReplayKit broadcast extension,
  Android a foreground service (app side); web has no source picker.

## 0.2.0

- Web support: the shared code no longer imports `dart:io`, `dart:isolate` or
  `Platform`; native-only code lives behind conditional exports.
- WebSocket signaling uses `web_socket_channel` (works in browsers; custom
  headers are native-only).
- `LocalNetworkSignalingAdapter` has a guest-only browser variant.
- Manual codes use zlib via `archive` with a decoded-size cap.
- File transfer: `Room.sendFile`, `sendFileBytes`, `FileOffered`, `FileOffer`,
  `FileTransfer` with progress, accept/reject, cancel, windowed backpressure,
  SHA-256 verification and stall/loss handling. Not resumable.
- `DataConfig`: `unreliableMaxRetransmits`, `maxFileSize`, `fileWindowBytes`,
  `maxActiveTransfers`, `fileOfferTimeout`, `fileStallTimeout`.
- Video constraints are plain numbers (portable across native and web).
- Audio input switching works on the web; output selection and speakerphone
  report `unsupported` there.
- Capture streams created for track switching are tracked and disposed.
- Testability: `PeerChannel` / `PeerChannelFactory` let room-protocol tests run
  with an in-memory fake instead of real WebRTC.
- Tests: room protocol, file transfer, browser variants, platform-independence
  guard; integration tests for file transfer and stats.
- Example app: file transfer UI, host display, per-peer path stats (direct vs
  relay), responsive video grid, web-aware LAN mode.

## 0.1.0

- Initial release: full-mesh rooms, audio/video, reliable and unreliable data
  channels with chunking and backpressure, authenticated signaling envelopes,
  manual / LAN / WebSocket signaling adapters, host migration, reconnection.
