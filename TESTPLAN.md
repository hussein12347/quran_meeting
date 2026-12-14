# Test Plan & Verification Record

## 1. Automated Verification (Measured)

All Phase 1–5 unit and widget tests run cleanly with `FakeSignaling`, `FakePeerLinkFactory`, `FakeLocalMedia`, `FakeAudioPlatform`, and `FakeScreenSharePlatform`:

| Suite | Scope | Result |
| --- | --- | --- |
| `test/meeting_v2_phase1_test.dart` | Codec round-trip (12 types), 128-bit base32 codes, backoff jitter, initiator policy, `seq` dedup, signaling outage -> `degraded`, strict teardown | `5/5` passed |
| `test/meeting_v2_phase2_test.dart` | 3–4 party mesh, max-4 cap enforcement, 1280x720->640x360 adaptive capture, airplane recovery, `MeetingV2Stage` 1–4 tile widget & offline banner | `2/2` passed |
| `test/meeting_v2_phase3_test.dart` | `AudioRouter` voice session + mid-call BT connect/disconnect fallback + speaker toggle; `0` SDP offers on `switchCamera`; `meeting-control` mute sync while `degraded` | `2/2` passed |
| `test/meeting_v2_phase4_test.dart` | 10x Android screen share start/stop (0 orphaned tracks/FGS), `MediaProjection.onStop` external stop, iOS disabled control + ReplayKit explanation | `2/2` passed |
| `test/meeting_v2_phase5_test.dart` | `StatsReport` -> `PeerStatsSnapshot` (`qualityLimitationReason`, RTT, candidate type, `< 1%` loss gate), 5 s handover grace, `CallWakelock` lifecycle, 20-cycle soak | `2/2` passed |
| `packages/p2p_rooms` legacy suite | Existing `p2p_rooms` protocol, file transfer, chat & matrix tests | `181/181` passed |

- Static analysis (`dart analyze --fatal-infos` on all Phase 1–5 files): **0 issues**.

## 2. Release & Platform Checklist

- Android `android/app/build.gradle.kts`: `minSdk = maxOf(flutter.minSdkVersion, 23)`, ProGuard/R8 rules at `android/app/proguard-rules.pro`.
- `flutter_webrtc`: pinned to `^1.7.0`.
- `ios/Podfile`: not generated in this Windows workspace (`ONLY_ACTIVE_ARCH = YES` to be verified on macOS runner).

## 3. Physical Device & Fault-Injection Matrix (To Record on Devices)

| Scenario | Low-End Android (2 GB) | Current Android | iPhone (iOS 15+) | Target Criterion |
| --- | --- | --- | --- | --- |
| Join -> first remote frame (Wi-Fi / 4G) | Pending device run | Pending device run | Pending device run | `< 1.5 s` Wi-Fi / `< 3 s` 4G |
| 30-min 1:1 RSS soak | Pending device run | Pending device run | Pending device run | RSS growth `< 10%` after 1 min |
| 300 ms / 5% loss WS proxy + kill 30 s | Pending proxy run | Pending proxy run | Pending proxy run | Media continues, auto-resume |
| 10 s Airplane mode toggle | Pending device run | Pending device run | Pending device run | Media back `< 5 s`, 1 tile/peer |
| Bluetooth connect/disconnect mid-call | Pending hardware run | Pending hardware run | Pending hardware run | Auto-route BT, no double audio |
| 3-party 60 s mesh frame drop | Pending device run | Pending device run | Pending device run | Dropped frames `<= 5%` |

