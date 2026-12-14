# Signaling & Control Protocol (`v: 1`)

## 1. WebSocket Signaling Envelope

All signaling frames are UTF-8 JSON objects matching:

```json
{
  "v": 1,
  "type": "offer",
  "room": "MFRGGZDFMZTWQ2LKNNWG23TPOJQW433N",
  "from": "alice",
  "to": "bob",
  "seq": 42,
  "ts": 1700000000000,
  "data": { "sdp": "v=0..." }
}
```

### Ordering & Replay Rules
- `seq` is strictly monotonic per sender. `MeetingRoom` drops duplicates and any envelope with `env.seq <= lastSeqBySender[env.from]`.
- `offer` and `answer` additionally guard against SDP rollback via `_lastAppliedSdpSeq` in `WebRtcPeerLink`.
- Glare is impossible by construction: only the peer with `localId.compareTo(remoteId) < 0` sends `offer`; the other side sends `renegotiate` and waits.

### Message Types

| `type` | Direction | `to` | `data` example |
| --- | --- | --- | --- |
| `hello` | Client -> Server | `null` | `{ "resumeToken": "rt-abc" }` |
| `join` | Client -> Server | `null` | `{ "token": "<jwt>", "displayName": "Alice" }` |
| `roster` | Server -> Client | `null` | `{ "participants": ["alice", "bob"], "resumeToken": "rt-abc" }` |
| `offer` | Peer -> Peer | `"bob"` | `{ "sdp": "v=0..." }` |
| `answer` | Peer -> Peer | `"alice"` | `{ "sdp": "v=0..." }` |
| `ice` | Peer -> Peer | `"bob"` | `{ "candidate": "...", "sdpMid": "0", "sdpMLineIndex": 0 }` |
| `renegotiate` | Peer -> Peer | `"alice"` | `{}` |
| `presence` | Peer -> Room | `null` | `{ "displayName": "Alice" }` |
| `leave` | Client -> Room | `null` | `{}` |
| `ping` | Client -> Server | `null` | `{}` |
| `pong` | Server -> Client | `null` | `{}` |
| `error` | Server -> Client | `null` | `{ "code": "full", "message": "Room full" }` |

### Heartbeat & Reconnect
- `WsSignalingClient` sends `ping` every `15 s`. Two missed `pong`s mark the socket dead.
- Reconnect uses exponential backoff (`1, 2, 4, 8, 16, 30 s` cap) with `±20%` jitter, failing over across configured endpoints and sending `hello { resumeToken }` without dropping active WebRTC media (`MeetingRoomState.degraded`).

## 2. In-Call Data Channel (`meeting-control`)

Reliable, ordered negotiated data channel (`id: 0`, label: `meeting-control`):

```json
{
  "v": 1,
  "type": "mute",
  "data": { "audioMuted": true, "videoMuted": false }
}
```

