# Changelog

## 0.5.0

- Added clean layered meeting architecture at `package:p2p_rooms/meeting.dart` (preserving `package:p2p_rooms/p2p_rooms.dart` compatibility):
  - Versioned `v: 1` signaling codec (`SignalingCodec`), `MeetingSignaling` + `JoinTokenProvider` (`kDebugMode`-guarded `debugNoOpJoinToken`), and `WsSignalingClient` with 15 s heartbeat, failover, jittered exponential backoff, and `hello { resumeToken }` resume.
  - Deterministic lexicographical `InitiatorPolicy` eliminating SDP glare by construction.
  - `WebRtcPeerLink` owning one `RTCPeerConnection` per peer, trickle ICE + candidate buffering, monotonic `seq` SDP guard, `replaceTrack` swaps, max-2 `restartIce()` before rejoin, `meeting-control` channel, `sampleStats()`, and strict teardown order.
  - Explicit 9-state `MeetingRoom` state machine enforcing 4-participant mesh cap, 5 s handover grace, `CallWakelock`, `AudioRouter`, and `MeetingScreenShare` (Android FGS + `onStop`; iOS disabled with ReplayKit explanation).
- Upgraded `flutter_webrtc` to `^1.7.0` and enforced Android `minSdk >= 23`.

