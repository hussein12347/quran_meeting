# p2p_rooms

Peer-to-peer rooms for Flutter. Participants create and join rooms and exchange
audio, video, JSON, text and binary data **directly between devices** over
WebRTC, with no media server, no SFU and no subscription service.

The package is infrastructure only. It never interprets your data: what a
message means (a page change, a cursor, a command) is up to your application.

> **Verification status (read this first).** The code was written against the
> real `flutter_webrtc` 1.6.3 / `webrtc_interface` 1.5.1 sources, but it has
> **not been compiled, analyzed or run on any device yet** because the
> authoring environment had no Flutter SDK. No platform is claimed as
> *verified*. Run the checklist in [doc/TESTING.md](doc/TESTING.md) first.
> Platforms below are marked "implemented", never "verified".

## What works without servers

| Mode | Internet needed | Server needed | Participants |
|---|---|---|---|
| `LocalNetworkSignalingAdapter` | No (same LAN/Wi-Fi) | No | Many |
| `ManualSignalingAdapter` (QR / copy-paste) | No on a LAN; **yes** + STUN across NATs | No | Many (one exchange per newcomer) |
| `WebSocketSignalingAdapter` + self-hosted relay | Yes | Your own relay (about 150 lines of Dart, included) | Many |
| Any of the above + public STUN | Yes | A third-party STUN server (free, disclosed) | Many |
| Any of the above + TURN | Yes | Your own TURN server (e.g. coturn) | Many |

**There is no way to connect two devices across the Internet with no
exchange of information at all.** WebRTC peers must swap session descriptions
(ICE credentials, DTLS fingerprints, candidates) through *some* channel first.
This package gives you three channels that cost nothing, and is honest about
what each can and cannot do. See [doc/REPORT.md](doc/REPORT.md).

## Platforms

| Platform | Status | Notes |
|---|---|---|
| Android | Implemented, **unverified** | `minSdk` 23 recommended by flutter_webrtc |
| iOS | Implemented, **unverified** | Needs camera/mic (and local-network) usage strings |
| macOS | Implemented, **unverified** | Needs sandbox entitlements |
| Windows | Implemented, **unverified** | Prebuilt libwebrtc downloaded at build time |
| Linux | Implemented, **unverified** | Prebuilt libwebrtc downloaded at build time |
| Web | Implemented, **unverified** | Shared code is free of `dart:io`; see "Web" below for its limits |

"Unverified" means: the code was written against the sources of flutter_webrtc,
dart_webrtc, web_socket_channel and archive, but it has **not been compiled,
analyzed or run on any platform**, and no cross-platform call (Android to iOS,
Android to Web, ...) has been tested. Do not treat any row as a support claim
until you have run the checks in [doc/TESTING.md](doc/TESTING.md).

Adapter availability:

| Adapter | Native | Web |
|---|---|---|
| `ManualSignalingAdapter` | yes | yes |
| `WebSocketSignalingAdapter` | yes | yes (no custom headers) |
| `LocalNetworkSignalingAdapter` | host and guest | **guest only**, using addresses in the invitation |

### Web

* Serve over HTTPS (or `localhost`): browsers only expose camera and microphone
  in secure contexts.
* A browser cannot open a listening socket or receive UDP broadcasts, so it can
  neither host a LAN room nor discover one. It can join a native host when the
  invitation carries the host's LAN addresses (QR code or pasted text).
* An `https://` page may not open `ws://` sockets (mixed content). Serve the
  page over plain `http://` on the LAN, or use `wss://` for the relay.
* Browsers cannot send custom headers on a WebSocket; passing `headers`
  throws `P2PErrorCode.unsupported` on the web.
* `Room.selectAudioOutput` and `setSpeakerphone` are not available on the web
  (`unsupported`); audio input selection works.
* Browsers ignore `maxRetransmits: 0`, so the unreliable channel uses
  `DataConfig.unreliableMaxRetransmits` (default 1, never 0).
* Key derivation runs through `compute`, which on the web executes on the main
  thread; a long password derivation can cause a short UI pause.
* Browser permission prompts are shown by the browser itself.

## Installation

```yaml
dependencies:
  p2p_rooms: ^0.2.0
```

Dependencies: `flutter_webrtc ^1.6.3`, `crypto ^3.0.3`, `archive ^4.7.1`, `web_socket_channel ^3.0.3`. Nothing else.

### Platform setup

**Android** - `android/app/src/main/AndroidManifest.xml`

```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.CAMERA" />
<uses-permission android:name="android.permission.RECORD_AUDIO" />
<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
<uses-permission android:name="android.permission.CHANGE_NETWORK_STATE" />
<uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS" />
<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
```

Set `minSdkVersion 23` and Java 8 compile options in `android/app/build.gradle`
(see the flutter_webrtc README) and add its ProGuard rules for release builds.
Request `CAMERA` / `RECORD_AUDIO` at runtime (for example with
`permission_handler`) before `enableAudio` / `enableVideo`; the package reports
a denial as `P2PException(permissionDenied)` but does not show prompts itself.

**iOS** - `ios/Runner/Info.plist`

```xml
<key>NSCameraUsageDescription</key><string>Video calls</string>
<key>NSMicrophoneUsageDescription</key><string>Voice calls</string>
<key>NSLocalNetworkUsageDescription</key><string>Find rooms on your Wi-Fi</string>
```

`NSLocalNetworkUsageDescription` is required for LAN mode on iOS 14+.

**macOS** - add to `DebugProfile.entitlements` and `Release.entitlements`:
`com.apple.security.network.client`, `com.apple.security.network.server`,
`com.apple.security.device.camera`, `com.apple.security.device.microphone`,
plus the matching `NSCameraUsageDescription` / `NSMicrophoneUsageDescription`
keys in `Info.plist`.

**Web** - add the web platform with `flutter create --platforms=web .`, then
serve the build over HTTPS (or run on `localhost`). No other setup is needed;
the browser asks for camera and microphone itself.

**Windows / Linux** - no manifest changes; the first build downloads libwebrtc.
A firewall prompt appears for LAN hosting (the host listens on a TCP port).

## Quick start

```dart
final p2p = P2PRooms();
await p2p.initialize(
  config: P2PConfig(signaling: LocalNetworkSignalingAdapter()),
);

// Host
final room = await p2p.createRoom(
  options: const RoomOptions(maxParticipants: 5, displayName: 'Ada'),
);
final qrText = room.invitation.encode(); // show as QR code

// Guest (another device on the same network)
final room = await p2p.joinRoom(
  invitationCode: scannedText,
  options: const JoinOptions(displayName: 'Bob'),
);

room.events.listen((event) {
  if (event is DataReceived) {
    print('${event.senderId}: ${event.data}');
  }
});

await room.sendData(
  {'type': 'custom_event', 'payload': {'value': 123}},
  reliability: DataReliability.reliable,
);

await room.enableAudio();
await room.enableVideo();
await room.leave();
```

`joinRoom(roomId: 'ROOM-123', password: '...')` also works when the adapter can
broadcast (WebSocket, LAN): the host is discovered by room id.

A complete app (QR invitations, manual exchange screen, video grid, JSON and
binary sending, event log, stats) is in [`example/`](example). Platform folders
are not checked in; run `flutter create --platforms=android,ios,macos,windows,linux .`
inside `example/` and apply the platform setup above.

## Rooms

* **Create / join / leave / close.** `leave()` by a host hands the host role to
  the longest-standing connected participant; `close()` (host only) ends the
  room for everyone.
* **Identity.** Room ids have 60 random bits (`K7QF-2XMP-9D4H`), participant ids
  130 bits, invitation tokens 128 bits, all from `Random.secure()`.
* **Topology: full mesh.** Every pair of participants has a direct
  `RTCPeerConnection`. For *n* participants each device keeps *n-1*
  connections and uploads each published video *n-1* times. Defaults: 5
  participants, hard cap 32 (data-only rooms can be much larger; video rooms
  should stay at 4-6). `Room.stats()` reports per-peer bytes, RTT, candidate
  type and TURN usage so you can measure.
* **No host relay of media.** A host-forwarding ("star") topology is
  deliberately not implemented: forwarding media makes the host an SFU with the
  corresponding CPU and uplink cost. Applications that want it can relay data
  themselves with `sendData(to: ...)`.
* **State.** `room.info` gives id, host, capacity, creation time, state,
  aggregate connection state and all `ParticipantInfo`s (including
  per-participant connection state and audio/video flags).
* **Admission.** `RoomOptions.joinPolicy` lets the host approve each joiner.

### Events

`room.events` is a stream of the sealed class `RoomEvent`: `RoomCreated`,
`RoomJoined`, `RoomLeft`, `RoomClosed`, `ParticipantJoined`, `ParticipantLeft`,
`ParticipantConnectionChanged`, `AudioStateChanged`, `VideoStateChanged`,
`RemoteStreamChanged`, `DataReceived`, `ConnectionStateChanged`,
`ConnectionError`, `Reconnecting`, `Reconnected`, `HostChanged`. Every event
carries `roomId` and a timestamp. Events emitted before your first `listen`
(for example `RoomCreated`) are replayed to that first listener. Each listener
has its own bounded buffer (`P2PConfig.eventBufferSize`); a listener that
pauses its subscription loses the oldest events rather than growing memory.

## Signaling

```dart
abstract interface class SignalingAdapter {
  SignalingCapabilities get capabilities;
  Map<String, dynamic> get invitationHints;
  Future<void> connect(SignalingSession session); // spec: connect()
  Future<void> sendSignal(String targetId, Map<String, dynamic> signal);
  Stream<SignalingMessage> get messages;
  Future<void> disconnect();
}
```

`connect` receives the room id, own id and host flag (a deviation from the
no-argument sketch; an adapter cannot work without them). Adapters only carry
opaque, already-authenticated envelopes. Write your own adapter for Matrix,
MQTT, a Nostr relay, a QR kiosk... anything that can move a JSON map.

### LAN: `LocalNetworkSignalingAdapter`

The host embeds a WebSocket relay on a random port and announces the room with
UDP broadcast beacons. The invitation carries the host's LAN addresses, so
scanning the QR code connects immediately; without them, the joiner listens for
the room's beacon. This is plain UDP broadcast, **not mDNS**: it needs no
plugin, but does not cross subnets and fails on Wi-Fi with client isolation.
Works with no Internet at all. On the web only the guest side exists (see
"Web" above).

### Manual: `ManualSignalingAdapter`

```dart
final manual = ManualSignalingAdapter();
manual.outgoing.listen((package) => show(package.code));       // or package.qrParts()
manual.receive(textPastedOrScanned);
```

Offline-capable. Per newcomer: guest shows an *offer* code, host applies it and
shows an *answer* code, guest applies it. Further participants of the room then
connect to each other through the existing host connection (signals are relayed
in-band over the encrypted data channel), so each newcomer needs exactly one
exchange with the host. Codes are zlib+base64url (decoded size is capped to resist decompression bombs); `qrParts()` splits a code
into QR-sized pieces that can be scanned in any order. Manual mode waits for ICE
gathering and sends complete descriptions (no trickle ICE). Increase
`P2PConfig.joinTimeout` (minutes) and `signalMaxAge` for human-speed exchange.
Reconnecting a dropped manual link needs a new exchange.

### Internet: `WebSocketSignalingAdapter`

```dart
WebSocketSignalingAdapter(Uri.parse('wss://signal.example.org'))
```

Run the relay from `server/` on any machine you control:

```sh
cd server && dart run bin/p2p_rooms_signaling.dart --port 8080
```

It forwards JSON between members of a room, enforces size/rate/room limits and
stores nothing. The client works in browsers too. Put it behind a TLS reverse proxy for `wss://`. It sees SDP
metadata (IP addresses) but cannot forge or alter it undetected (see Security)
and never sees media or application data.

## STUN / TURN

```dart
P2PConfig(
  signaling: adapter,
  ice: IceConfig(servers: [
    IceServer(urls: ['stun:stun.l.google.com:19302']),             // optional
    IceServer(urls: ['turn:turn.example.org:3478'], username: 'u', credential: 'c'),
  ]),
)
```

* **No servers (default).** Candidates are local interfaces only: works on a
  LAN or between hosts with public addresses.
* **STUN** tells a device its public address so it can punch through most home
  NATs. `IceConfig.publicStun` is an opt-in preset using Google's public
  servers (free, but a third party learns your IP; self-hosting coturn avoids
  that). STUN costs the server almost nothing, but is not guaranteed.
* **TURN** relays traffic when direct connection is impossible (symmetric NAT
  on both sides, strict corporate firewalls, some mobile carriers). It cannot
  be free: someone pays for the relay bandwidth. Self-host coturn if you need
  it. `IceTransportPolicy.relay` forces relaying and hides local addresses.
* Check `ConnectionStats.usesRelay` to see which path a link took. If no path
  works the link ends in `ParticipantConnectionState.failed` and a
  `ConnectionError` is emitted; nothing is simulated.

## Audio and video

```dart
await room.enableAudio();                  // microphone on, published to everyone
await room.muteAudio(true);                // no renegotiation
await room.disableAudio();                 // releases the microphone
await room.enableVideo(config: const VideoConfig(width: 1280, height: 720, frameRate: 30, maxBitrateKbps: 1500));
await room.switchCamera();                 // front/rear on mobile, next device on desktop
await room.selectVideoInput(deviceId);     // camera selection
await room.selectAudioInput(deviceId);     // native platforms
await room.selectAudioOutput(deviceId);    // desktop
await room.setSpeakerphone(true);          // Android / iOS
final devices = await room.devices();
```

The package gives you streams, not widgets:

```dart
room.localStream;                          // MediaStream? for a local preview
room.events.where((e) => e is RemoteStreamChanged);  // attach e.stream to an RTCVideoRenderer
```

Media travels as SRTP over DTLS. Capture or permission failures throw
`P2PException` (`permissionDenied`, `mediaFailure`); a device that stops later
emits `ConnectionError`. Resolution is requested through `mandatory.min*`
constraints, which flutter_webrtc's Android capturer reads; behavior on other
platforms needs device verification. In a mesh, video upload cost grows with
each participant: lower `maxBitrateKbps` for larger rooms.

## Data

```dart
await room.sendData({'type': 'custom_event'});                    // JSON, reliable
await room.sendData('hello', to: participantId);                  // UTF-8 text to one peer
await room.sendData(bytes, topic: 'file');                        // Uint8List
await room.sendData({'x': 1, 'y': 2},
    reliability: DataReliability.unreliable, topic: 'pointer');   // newest wins
```

Every send returns a `SendReport` (who accepted, who was skipped because of
congestion, who failed and why). Received messages arrive as `DataReceived`
with `senderId`, `data`, `kind`, `reliability`, `topic`, `sequence`,
`sizeBytes`, `receivedAt`. `topic` is a free label the package never reads.

**Reliable** messages use an ordered, retransmitting channel. Payloads larger
than `DataConfig.chunkSize` (16 KiB) are split into numbered chunks, sent one
at a time with backpressure (the sender waits while the channel buffers more
than `highWaterMark`, 1 MiB) and reassembled with bounded memory. Limits:
`maxMessageSize` 16 MiB, at most 8 incomplete incoming transfers per sender,
32 MiB total reassembly buffer, 30 s inactivity timeout. A malformed or
out-of-order transfer is discarded and reported as `ConnectionError`.

**Unreliable** messages use an unordered channel with at most `unreliableMaxRetransmits` retransmissions (default 1; 0 is rejected because browsers ignore it). They
are limited to `maxUnreliableMessageSize` (16 KiB, never chunked), are skipped
(reported in `SendReport.dropped`) while the channel buffers more than
`unreliableDropThreshold`, and the receiver discards messages older than the
newest already seen from the same sender and topic. Use them for cursors and
live strokes where a lost update is harmless.

Choose reliable for anything that must not be lost or reordered.

### Files

```dart
// Sender
final transfer = await room.sendFileBytes(
    to: peerId, name: 'photo.jpg', bytes: bytes, mimeType: 'image/jpeg');
transfer.progress.listen((p) => print(p.fraction));
await transfer.done;                       // completes after the receiver verified it

// Receiver
room.events.whereType<FileOffered>().listen((event) async {
  final incoming = await event.offer.accept();   // or event.offer.reject()
  final bytes = await incoming.readAll();        // or listen to incoming.data
});
```

`sendFile` takes a `Stream<List<int>>`, so large files can be streamed from
disk without loading them into memory. The protocol is offer / accept or
reject, then chunks under a credit window (`DataConfig.fileWindowBytes`) that
the receiver extends as the application consumes data, so a slow consumer slows
the sender instead of growing memory. The receiver checks size and SHA-256.
Either side can `cancel()`; a lost or rebuilt connection, a stalled peer
(`fileStallTimeout`), a short source or a digest mismatch fail the transfer
with a `P2PException` on `done`. Limits: `maxFileSize`, `maxActiveTransfers`,
`fileOfferTimeout`.

**Transfers are not resumable.** A failed transfer starts again from byte 0.
File names are untrusted: sanitize them before touching a file system.

## Reconnection

Heartbeats run on a dedicated control channel. A peer that is silent for
`heartbeatTimeout` (16 s) or whose ICE/DTLS state turns `failed` (or stays
`disconnected` 4 s) is recovered with up to `RetryPolicy.maxAttempts` attempts
(default 5, exponential backoff 1 s to 30 s with jitter): first ICE restarts,
then a full peer-connection rebuild. Events: `Reconnecting`, then `Reconnected`
or `ConnectionError`. Retries are always bounded. The host removes a
participant it cannot recover; if participants lose the host, the
longest-standing remaining participant becomes the host.

## Security

* **Media and data channels:** DTLS-SRTP / DTLS-SCTP, standard WebRTC.
* **Signaling integrity:** every signaling envelope carries an HMAC-SHA256 over
  room id, sender, recipient, timestamp, random nonce, kind and body, keyed
  with a key derived from the room secret (PBKDF2-HMAC-SHA256, salted with the
  room id; 20 000 iterations for passwords, a random 128-bit token otherwise).
  Tampering, wrong-room envelopes, stale timestamps (default 10 min) and
  replayed nonces are dropped. Because the SDP's DTLS fingerprint is covered by
  the MAC, a relay without the secret cannot swap in its own certificate.
* **Membership:** only a joiner whose first offer authenticates reaches the
  host's admission logic; other members accept offers only from participants in
  the host's roster; capacity and the optional `joinPolicy` are enforced by the
  host.
* **Secrets:** every room has one: a random token embedded in the invitation,
  or your password (never put in the invitation). Anyone who holds the QR code
  holds the token, so treat invitations as credentials.
* **Not provided:** per-participant identity (the secret is shared, so a member
  can impersonate another member's id in signaling), confidentiality of signaling
  (SDP is authenticated, not encrypted), protection against a malicious host
  (it knows the secret and relays signals), or protection from a weak password
  (an eavesdropper on signaling can brute-force it offline).
* **An unguessable room id is not security.** The id only routes; the secret
  authenticates.
* **No client can prove which app it is.** A public client library cannot
  guarantee exclusive use by your application. If you need that, authenticate at
  your own relay with a server-verified credential (pass headers via
  `WebSocketSignalingAdapter(headers:)`).
* The package contains no application secrets and no hard-coded endpoints.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| `joinTimeout` | Wrong secret/invitation, host offline, different network and no STUN, LAN client isolation, firewall blocking the host's TCP port |
| Stuck `connecting`, then `failed` | Symmetric NAT or strict firewall: add STUN, then TURN. Check `Reconnecting` events and `stats()` |
| Works on Wi-Fi, fails on mobile data | Carrier-grade NAT: needs TURN |
| `permissionDenied` | OS permission missing or refused; see platform setup |
| LAN join finds nothing | Not the same subnet, AP isolation, iOS local-network permission denied |
| Manual code "addressed to another participant" | Applied your own code or another guest's code |
| No remote video | Attach `RemoteStreamChanged.stream` to an initialized `RTCVideoRenderer`; check the sender's `VideoStateChanged` |
| Data dropped | `SendReport.dropped` (unreliable congestion) or `failed`; messages above the size limits throw `messageTooLarge` |

Enable `P2PConfig(logger: print)` for diagnostics (never contains secrets or
payloads).

## Limitations

* Full mesh does not scale to large video rooms.
* Only one room per `P2PRooms` instance (one adapter serves one room).
* Host migration is deterministic (lowest join order) but not partition-proof;
  new invitations after migration are issued by the new host (`room.invitation`).
  With `LocalNetworkSignalingAdapter` the embedded relay disappears with the old
  host, so *new* joiners can no longer be admitted after the host leaves.
* Manual signaling cannot recover a dropped link without a new exchange.
* Camera/mic constraint handling and `RTCRtpSender.setParameters` differ per
  platform; device selection APIs are those of flutter_webrtc.
* Web limits are listed under "Platforms". Direct connections are never
  guaranteed: networks with symmetric NAT or strict firewalls need TURN, and
  `ConnectionStats.usesRelay` tells you when a relay carried the traffic.
* No background/foreground-service handling (add your own on Android
  and iOS), no screen sharing, no end-to-end encryption beyond DTLS (relevant
  only if you add forwarding).
* Not compiled or run by the author; see the verification note under Platforms.

## More documentation

* [doc/ARCHITECTURE.md](doc/ARCHITECTURE.md) - layers, protocol, state machines
* [doc/REPORT.md](doc/REPORT.md) - research findings and what needs servers
* [doc/TESTING.md](doc/TESTING.md) - test strategy and the device test matrix

License: MIT.


## 0.3.0 features (unverified)

All of this is **uncompiled and untested on real devices**. Unit tests (when
run) exercise the protocol over in-memory links only and are not evidence that
WebRTC works on any platform.

```dart
// Nostr signaling (your own relay list; none is bundled as a service)
final config = P2PConfig(
  signaling: NostrSignalingAdapter(relays: [Uri.parse('wss://relay.example')]),
  ice: PublicStun.config.withServers(TurnServers.custom(
      urls: ['turn:turn.example:3478'],
      username: myUser, credential: myCredential)), // never hard-code secrets
);

// Join approval
final room = await p2p.createRoom(
    options: const RoomOptions(requireApproval: true));
room.events.listen((e) { if (e is JoinRequested) e.approve(); /* or e.deny() */ });

// Screen share + control
await room.screenShare.start(const ScreenCaptureOptions());
room.remoteControl.setAllowList({participantId}); // sharer decides
```

Extensions: implement `RoomExtension` and call `room.registerExtension(...)`.
Public relays and free STUN are best-effort; TURN credentials (ExpressTURN,
Metered) are yours and must come from your own account at runtime.

The example app (`example/lib/main.dart`, `features.dart`) wires every feature:
Nostr/LAN/WebSocket/manual signaling, STUN and TURN fields (credentials typed
at run time or via `--dart-define=TURN_USER/TURN_PASS`), join approval dialog,
screen share with source picker, control requests, allow-list, drawing overlay,
and a chat built as a `RoomExtension`. It has never been compiled.


## Chat and permanent meeting links (0.4.0, unverified)

```dart
final identity = ChatIdentity.generate();            // or fromPrivateKey(nsec)
final pool = RelayPool(relays: [Uri.parse('wss://relay.example')],
    authSigner: identity.signer);
final chat = ChatService(identity: identity, pool: pool, store: myStore);
await chat.start();                                  // works offline too

await chat.sendDirect(peerNpub, 'hello');            // queued if offline
final g = await chat.createGroup('team', [npubA, npubB]);
await chat.sendGroup(g.id, 'hi all');

final meetings = MeetingService(
  chat: chat,
  rooms: NostrMeetingRoomFactory(relays: relays, config: myP2PConfig),
);
final link = meetings.linkWith(peerHex);             // same link forever
final session = await meetings.open(link);           // join or start
```

What it does and does not do:
- Messages are NIP-17 gift wraps like 0xchat's. Whether a relay *keeps* a wrap
  for an offline recipient is the relay's policy; many public relays prune
  quickly or require authentication. Use relays you trust and publish inbox
  relays (`publishInboxRelays`).
- `sent` means relays accepted the wraps; there are no read receipts.
- Groups are fan-out: one wrap per member, so cost grows with size.
- Meeting links name a conversation and contain no secret. Only people in
  that conversation receive the announcement of the live session. Two people
  opening a dead link simultaneously can create two sessions.
- Persistence is yours: implement `ChatStore` (the bundled one is memory-only)
  and keep the private key in secure storage.
- Compatibility with 0xchat's DMs is intended through `nostr_core_dart` but was
  never tested against the app. Groups use NIP-17 multi-recipient messages
  with a `g` tag, not 0xchat's MLS or kind-40/42 groups.
