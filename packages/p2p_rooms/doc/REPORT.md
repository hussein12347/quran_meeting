# Feasibility report

Status (0.2.0): design and code complete; **not compiled, analyzed or run on
any platform** (no Flutter SDK was available to the author; downloads were
blocked). Nothing below is a measured result.

## Dependencies (checked against pub.dev / source)

| Package | Constraint | Checked version | Purpose |
|---|---|---|---|
| flutter_webrtc | ^1.6.3 | 1.6.3 source read | WebRTC (depends on webrtc_interface 1.5.1) |
| crypto | ^3.0.3 | - | HMAC-SHA256, SHA-256 |
| archive | ^4.7.1 | 4.7.1 source read | zlib for manual codes (works on web) |
| web_socket_channel | ^3.0.3 | 3.0.x source read | WebSocket on native and web |
| flutter_lints (dev) | ^4.0.0 | - | lints |

Re-verify with `flutter pub get` and `flutter pub outdated`; versions drift.

## Comparison with the uploaded ZIP package (merge report)

Merged selectively, not copied:

| Area | Taken from ZIP (re-implemented / adapted) | Kept from this package |
|---|---|---|
| Web | conditional-import approach, web WebSocket, browser LAN variant, zlib instead of gzip | all native behavior |
| Resource handling | disposal of capture streams and tracks | media controller state machine |
| Signaling | WebSocket client stability and reconnect ideas | `RelayClient` with bounded, jittered retry |
| Files | streaming transfer idea | own protocol: credit window, SHA-256, cancel, no resume |
| Tests | in-memory test harness idea | `PeerChannel` seam, protocol tests |

Deliberately not taken: star (host-forwarded) topology, anything that weakened
host migration, HMAC/replay checks or the join policy. Every 0.1.0 feature is
still present.

## Web findings (from reading dart_webrtc / flutter_webrtc source)

* `maxRetransmits <= 0` is ignored by dart_webrtc, so the unreliable channel
  uses at least 1.
* `selectAudioOutput` / speakerphone are native-only or per-renderer.
* Browsers cannot host sockets, listen for UDP or set WebSocket headers.
* `ws://` from an `https://` page is blocked as mixed content.
* Android's plugin mishandles `{ideal: n}` constraints and iOS accepts only
  string `ideal`; plain numbers are used instead.

## Alternatives examined

* **peer_rtc, dart_libp2p, dart_libp2p_webrtc, webrtc_dart**: looked at as
  possible bases. They either target different problems (libp2p stacks, pure
  Dart WebRTC without mobile media capture) or were too immature to depend on
  for audio/video on mobile. Decision: build on flutter_webrtc, the only option
  with native media capture on all five target platforms. This is a judgment
  from reading, not a benchmark.

## Without any server

* Same LAN, no Internet: **works** (LAN adapter, or Manual).
* Different networks: **impossible without an exchange of connection data**
  (Manual codes, any channel) **and** usually STUN so each side learns its
  public address. If both sit behind symmetric NAT or carrier NAT, a relay
  (TURN) is required and costs someone bandwidth.
* True zero-infrastructure Internet P2P does not exist in WebRTC.

## What needs which service

| Need | Required |
|---|---|
| LAN rooms | nothing |
| Manual QR/code rooms on a LAN | nothing |
| Manual rooms over the Internet | a way to move codes (chat app) + STUN, TURN if NATs are hostile |
| Automatic Internet rooms | self-hosted relay in `server/` (one small process) |
| Hostile NATs / corporate firewalls / many mobile carriers | TURN (self-hosted coturn) |

## Risks, unverified

* Compilation, analyzer cleanliness and all tests.
* Video constraint handling on iOS/desktop; `setParameters` bitrate cap.
* UDP broadcast: blocked by client isolation, not routed across subnets.
* iOS local network permission flow.
* Manual SDP codes are large (QR is chunked); scanning UX unmeasured.
* Mesh CPU/bandwidth limits unmeasured.
* Offline password guessing by an eavesdropper on signaling.
* Dual-host after partition.
* Web: browser WebRTC behavior, `compute` on the main thread, permissions UX.
* File transfer throughput and memory on real data channels (unit-tested only
  against an in-memory channel).
* Cross-platform pairs (Android-iOS, Android-Windows, Android-Web, Web-Web)
  have **not** been tested.
* No platform is claimed verified.
