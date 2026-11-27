# Testing

## First run (required before trusting anything)

```sh
flutter pub get
dart format .
flutter analyze
flutter test
cd example && flutter create --platforms=android,ios,macos,windows,linux,web . && flutter pub get
flutter build apk && flutter build ios --no-codesign && flutter build macos
flutter build windows && flutter build linux && flutter build web   # each on its own OS
flutter test integration_test/loopback_test.dart -d <desktop-or-device>
cd .. && flutter pub publish --dry-run     # never publish from CI of this repo
```

Expect to fix compile or lint errors on the first run: the code was never
compiled. Add a `repository:` field to `pubspec.yaml` before the dry run.
Unit tests marked `@TestOn('vm')` (real sockets, platform guard) are skipped in
browsers; run `flutter test --platform chrome` to check the rest compiles for
the web. Passing unit tests is **not** evidence that real WebRTC works.

## Automated

* `test/` (unit, host VM): ids and security (incl. PBKDF2 vectors), framing and
  reassembly, config/retry/event hub, signaling adapters (manual, hub, real
  loopback WebSocket relay, LAN loopback), room lifecycle (host-only room, forged
  signal ignored).
* `example/integration_test/loopback_test.dart`: real WebRTC between rooms in one
  process over an in-memory adapter: 2-peer JSON/text/1 MiB binary/ordering of
  200 messages/unreliable/stats; 3-peer mesh; host leave and migration; close;
  wrong password; room full. Needs a device or desktop with the native plugin.

* `test/room_protocol_test.dart`, `test/file_transfer_test.dart`: room admission,
  roster, host migration, data and files over an in-memory `PeerChannel` (no
  WebRTC). `test/platform_independence_test.dart`: shared code imports no
  native-only library and has no TODO markers.
* Integration additionally covers a 3 MiB file with verification, rejection,
  and a stats sanity check.

Not covered by automation: real NAT traversal, audio/video quality, network
interruption, mobile permissions.

## Manual device matrix (3-4 devices, mixed platforms)

1. LAN, QR join: create, 3 joins; check roster on all, join/leave events.
2. Audio: speak on each device; mute/unmute; hear remote; switch output.
3. Video: enable/disable camera, flip camera, remote renderer shows stream.
4. Data: JSON, 512 KiB binary, pointer stream; check order and `SendReport`.
5. Host leaves: `HostChanged`, remaining peers still connected and can invite.
6. Interruption: toggle Wi-Fi 10 s on a guest: `Reconnecting`, `Reconnected`.
   Disable 60 s: `ConnectionError`, participant removed.
7. Manual mode across two networks with STUN; then without STUN (expect failure
   or relay need, record it).
8. WebSocket relay behind TLS; kill relay mid-room (existing links must stay up).
9. Wrong password / forged invitation: join must fail.
10. Record `stats()` (candidate type, RTT, relay use) per scenario in a table.

## Cross-platform matrix (all **not yet run**)

Record result, date, versions and candidate type for each pair:

| Pair | Status |
|---|---|
| Android - Android | untested |
| Android - iOS | untested |
| Android - Windows | untested |
| Android - Web | untested |
| Web - Web | untested |
| macOS / Linux with any of the above | untested |

Web checks: serve over HTTPS or localhost; allow camera and microphone; join a
native host via QR (LAN hints, `http://` page for `ws://`) and via `wss://`
relay; send a file in both directions; confirm unsupported calls
(`selectAudioOutput`) report `unsupported` rather than crashing.
Also test with a TURN server (self-hosted coturn) and confirm `usesRelay`.
