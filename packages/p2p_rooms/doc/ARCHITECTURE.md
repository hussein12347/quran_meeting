# Architecture

## Layers

```
P2PRooms (api)            facade: initialize / createRoom / joinRoom / dispose
  Room (room)             roster, admission, host migration, recovery, public API
    PeerChannel (peer)    seam: PeerLink (real WebRTC) or an in-memory fake in tests
    PeerLink (peer)       one RTCPeerConnection + 3 data channels per remote peer
    FileTransferService   offer/accept, credit window, SHA-256, cancel
    MediaController       capture, mute, device selection, publishing
    FrameCodec/Reassembler  data framing, chunking, bounded reassembly
    SignalAuthenticator   HMAC envelopes, replay guard
  SignalingAdapter        Manual | LocalNetwork | WebSocket | yours
```

## Platform split

Shared code (everything under `lib/` except `signaling/io/` and
`signaling/ws/ws_connect_io.dart`) must not import `dart:io`, `dart:isolate`
or `dart:ffi`; `test/platform_independence_test.dart` enforces this. Native-only
pieces are selected with conditional exports (`if (dart.library.io)`):

* `ws/ws_connect*.dart`: `openWebSocket(uri, headers)`; the IO variant uses
  `IOWebSocketChannel` (headers, ping), the web variant `WebSocketChannel.connect`
  and rejects headers.
* `local_network_signaling_adapter*.dart`: native host + guest, or the web
  guest-only variant. Shared address logic lives in `lan_hints.dart`.
* Platform checks use `kIsWeb` / `defaultTargetPlatform`; CPU-heavy key
  derivation uses `compute`.

Dependencies point downward only. `SignalingAdapter` knows nothing about
WebRTC; `PeerLink` knows nothing about rooms. `Room` depends on the `PeerChannel`
interface and receives a `PeerChannelFactory`, so the room protocol (admission,
roster, host migration, data, files) is unit-tested without WebRTC.

## Topology

Full mesh. Each pair has one `RTCPeerConnection`; n participants means
n(n-1)/2 connections, n-1 per device. Upload cost of video is (n-1) x bitrate.
A star topology (host forwards media) is not implemented because it turns the
host into an SFU. Data can be relayed by the application via `sendData(to:)`.

## Negotiation: fixed initiator

Native flutter_webrtc has no rollback, so glare must be impossible. For every
pair the participant with the lower join order (or the host, for a newcomer) is
the **initiator**; only it creates offers. A responder that needs a new
negotiation (it added a track) sends a `renego` control message and the
initiator creates the offer. Data channels are **negotiated** (fixed ids
0 control, 1 reliable, 2 unreliable), so no `ondatachannel` race exists.

## Signaling protocol

Adapters move opaque maps. Every envelope is
`{v, r(room), f(from), t(to), ts, n(nonce), k(kind), b(body), m(MAC)}`.
Kinds: `offer`, `answer`, `candidate`, `join`, `welcome`/`deny`. The MAC is
HMAC-SHA256 over a canonical JSON of the other fields, with a key from
PBKDF2-HMAC-SHA256(secret, salt = room id). Receivers drop wrong room, wrong
recipient, bad MAC, stale `ts`, and replayed `n` (bounded cache).

Routing in `Room`:

1. Direct: adapter delivers to the target (WebSocket relay, LAN hub).
2. In-band: once a control channel is open, signals for third parties travel
   as `sig` messages through the host (`relay`), which stamps the sender.
   This is how Manual mode connects participants 3..n with no further codes.

## Control channel messages

`hb` heartbeat, `roster`, `joined`, `left`, `host`, `media` (audio/video
flags), `renego`, `sig`, `relay`, `close`. The host owns the roster; it
assigns join order and broadcasts changes.

## Data frames

`version(1) kind(1) flags(1) topicLen(1) messageId(4) sequence(4) topic [chunkIndex(4) chunkCount(4) total(4)] payload`.
Kinds: json, text, binary. Reliable messages above `chunkSize` are split;
`Reassembler` enforces per-sender transfer count, total bytes, declared-size
cap and inactivity timeout. Unreliable frames are single, with serial-number
comparison so only newer sequences per (sender, topic) are delivered.

Backpressure: before each chunk the sender checks `bufferedAmount`; above
`highWaterMark` it waits for `onBufferedAmountLow` (threshold `lowWaterMark`)
or `backpressureTimeout`, then throws `backpressureTimeout`.

## File transfer

Reserved topics on the reliable channel carry `offer`, `accept`/`reject`,
`chunk`, `ack`, `cancel`, `done`. The sender streams chunks while
`sent - acked < fileWindowBytes`; the receiver acks only what the application
has consumed (pausing the `data` stream stops the acks). On completion the
receiver compares length and SHA-256 with the offer. Failure paths: reject,
offer timeout, cancel by either side or by abandoning `data`, stall timeout,
connection loss, short source, digest mismatch. There is no resume: a rebuilt
connection fails active transfers.

## Lifecycle and recovery

`PeerLink` status: `connecting -> connected -> (disconnected) -> recovering ->
connected | failed -> closed`. Recovery: ICE restart attempts
(`RetryPolicy.iceRestartAttempts`), then rebuild with a new generation number so
callbacks from the old connection are ignored. Delays: exponential, capped,
jittered. Host loss: remaining participants elect the lowest join order, which
announces `host` and rebuilds the roster.

## Events

`EventHub` gives each listener a bounded queue; the first listener receives the
backlog from before it subscribed. Events are a sealed class hierarchy.

## Known design limits

* Partition can yield two hosts after migration; no consensus protocol.
* Shared room secret: authenticates membership, not individual identity.
* LAN relay lives in the host process; it ends with the host.
* Browsers cannot host LAN rooms; web guests need addresses from the invitation.
* File transfers are not resumable and are limited by `maxFileSize`.
* Direct connectivity is never guaranteed; TURN is the only fallback.
