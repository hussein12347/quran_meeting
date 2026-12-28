<div align="center">

**بفضل الله وبرحمته - وما أسألكم عليه أجرا إن أجري إلا على رب العالمين**

# Quran Meeting — مجالس القرآن

**Peer-to-peer Quran recitation meetings with Tajweed-grade WebRTC audio, a synchronized vector Mushaf, and real-time recitation tracking.**

[![Flutter](https://img.shields.io/badge/Flutter-%3E%3D3.44.0-02569B?logo=flutter)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-%5E3.11.0-0175C2?logo=dart)](https://dart.dev)
[![Platforms](https://img.shields.io/badge/Platforms-Android%20%7C%20iOS%20%7C%20Web%20%7C%20Windows-informational)](#getting-started)
[![Languages](https://img.shields.io/badge/Languages-14%20(RTL%20%26%20LTR)-0D9488)](#localization)

</div>

---

## What It Is

**Quran Meeting** (`the_great_quran`) is a cross-platform Flutter app built for live Quran recitation circles (*Maglis*). Participants join with a **5-digit room code** or link (`https://natlu.pages.dev/<code>` / `natlu://maglis/<code>`) over a **4-person full-mesh WebRTC** session with no media server in the middle. Voice, camera video, screen sharing, chat, and word-level Mushaf recitation highlights travel directly between peers.

Inside a meeting—or solo—the app renders an offline **vector Mushaf** (`qvp_flutter`) powered by a single-source-of-truth highlighting engine (`HighlightingController`) backed by real-time AI recitation tracking (`quran_tarteel` / TajweedFormer), Hifz (Hide Verse) masking, mistake logging, and synced audio playback.

---

## Engineering Highlights

### 1. Maglis P2P Engine (`lib/maglis/`)
- **Full-mesh WebRTC + automatic peer relay**: Up to 4 participants (`maxRemotePeers = 3`) with a direct `MaglisLink` per peer. If two peers cannot link directly, another mutually connected participant relays packets without being able to read or forge them.
- **Glare-free negotiation**: Only the lower peer ID makes SDP offers. Voice, camera, and screen share transceivers are pre-negotiated from the start, so toggling video or screen sharing never requires a new offer/answer round.
- **Per-meeting cryptographic identity (`MaglisIdentity`)**: Generates an ephemeral `secp256k1` keypair per meeting (`bip340` public key = peer ID). Signaling messages are encrypted end-to-end with pairwise ECDH + directional HMAC-SHA256 + **AES-GCM** (`DartAesGcm`) and signed as Nostr events—so even someone with the room code cannot spoof another participant.
- **Decentralized signaling + edge reserve (`MaglisRelayFleet`)**:
  - Uses 4 free public **Nostr relays** (`relay.primal.net`, `nostr.mom`, `relay.snort.social`, `purplerelay.com`) with blinded room tags.
  - Falls back to a **Cloudflare Worker Durable Object** (`maglis_relay/src/index.js`) using the **WebSocket Hibernation API** with edge-level `ping`/`pong` auto-responses, 64 KB UTF-8 payload caps, and 60 msg/s rate limiting.
  - Fleet configuration (`maglis_relay/maglis_config.json`) refreshes remotely without app updates (jsDelivr → GitHub Raw → Worker `/config`).
  - Supports ephemeral **Cloudflare TURN** credentials (`/turn`) with built-in STUN/TURN fallback, capped at 2 STUN + 6 TURN servers (Windows WebRTC crashes on a 9th ICE server).
- **Compact packet protocol (`MaglisPacket`)**: 3-bit packet header slots (`0..6`: `snapshot`, `recitationUpdate`, `floorClaim`, `floorRelease`, `ping`, `leave`, `sealed`) plus extension slot `7` (`chat`, `peerMeta`, `hostAction`: `muteAll`, `endForAll`, `syncPage`, `muteOne`).
- **Revisioned admission control (`MaglisGate`)**: Supports *Ask Before Join* / waiting rooms (`JoinRequestBar`). Admitted and removed peer sets carry a monotonic revision number and are replicated across participants so gate rules survive host departure.

### 2. Tajweed-Grade Audio & Adaptive Video
- **Hi-Fi Opus profile (`MaglisMediaHelper`)**: Explicitly disables AGC, noise suppression, and high-pass filtering so whispered letters (*Hams*), *Ghunnah*, and *Madd* are never clipped or pumped. Echo cancellation disables automatically when wired/Bluetooth headphones are connected.
- **Custom SDP Opus tuning**: `48 kHz` full-band mono, `useinbandfec=1` (in-band packet-loss repair), `usedtx=0` (preserves quiet Madd and breath pauses), `ptime=40` (cuts ~10 kbit/s header overhead), and dynamic bitrate (`maxaveragebitrate=48000`).
- **Bandwidth-aware video (`MaglisVideo`)**:
  - Camera: `640×480` up to `350 kbps` / `20 fps` (`MAINTAIN_FRAMERATE` for clear lip movement during Tajweed), scaling down to `180 kbps` (TURN), `100 kbps` (small tile), or `60 kbps` (small + TURN).
  - Screen share: up to `700 kbps` / `10 fps` (`MAINTAIN_RESOLUTION` for readable text), `350 kbps` / `5 fps` when relayed.
  - Receiver-driven sizing (`MaglisNeeds`: `off` / `small` / `full`) and automatic picture hold-back so voice always takes priority on weak links.

### 3. Vector Mushaf, Recitation Tracking & Hifz
- **Offline vector Mushaf (`lib/mushaf/`)**: Renders bundled vector pages (`assets/pages.tar.xz`) via `qvp_flutter`. Thin `CustomPainter` layers driven by `MushafLive` notifiers update cursors, audio progress, and highlights without rebuilding widgets or re-rasterizing page ink.
- **Single source of truth (`HighlightStore` / `HighlightingController`)**: Flat `O(1)` bit-packed `QuranCoordinate.packWordKey` store unifying local ASR verdicts, remote Maglis highlights, and audio playback tracking.
- **AI recitation engine (`TarteelRecitationEngine`)**: Wraps `quran_tarteel` with real-time scoring, Tajweed warnings, voice search, and **Hands-Free Mode** (`HandsFreeMode`) that arms page-anchor detection when recording without a selected ayah.
- **On demand**: Neither the page engine nor the recitation engine runs at app start. The Mushaf button starts both, they stay for the rest of the meeting, and leaving it ends them (`RecitationOrchestrator`).
- **Hifz & Mistake Log**: Hide Verse mode masks unrecited words using native vector invisible ink while highlighting the selected ayah and awaited word cursor box. `MistakeLog` tracks the current solo take in Mushaf order (`SplayTreeMap`) and removes a word as soon as it is recited correctly.
- **Meeting UX (`lib/ui/zoom/`)**: Zoom-inspired dark meeting stage (`ZoomSessionScreen`), speaker/gallery layout with hold-to-pin, floating `MeetingStrip` over the Mushaf, waiting room bar, in-meeting chat, participants & host controls, recurring schedule support (`once`, `weekly`, `monthly`, `yearlyDates`), Personal Meeting ID, and searchable history (`MeetingStore`).

---

## Architecture

```text
lib/
├── main.dart                    # Entry point, media_kit init (Windows), theme & l10n
├── app/
│   ├── recitation_orchestrator.dart  # Owns engine, audio, highlighting & surface switching
│   ├── hands_free_mode.dart          # Page-anchor arming when no ayah is selected
│   ├── maglis_broadcaster.dart       # Bridges recitation updates to MaglisController
│   └── teacher_link.dart             # Teacher guidance integration
├── audio/                       # just_audio / audio_service / media_kit, downloads & Husary timings
├── core/
│   ├── highlighting_controller.dart  # O(1) bit-packed HighlightStore & single state machine
│   ├── maglis_link_service.dart      # App Links / deep link parsing (natlu.pages.dev, natlu://)
│   ├── mistake_log.dart              # Ephemeral per-take mistake tracker in Mushaf order
│   └── quran_coordinate.dart         # Packed (surah, ayah, word) keys & typography helpers
├── engine/                      # RecitationEngine interface & TarteelRecitationEngine
├── l10n/                        # 14 ARB localization files & generated delegates
├── maglis/
│   ├── maglis.dart              # Public barrel API (isolated from UI & Mushaf)
│   ├── maglis_controller.dart   # Session facade, speaker tracking, floor & participant state
│   ├── maglis_network.dart      # Mesh topology, relaying, heartbeat & connectivity recovery
│   ├── maglis_packet.dart       # Binary/ext wire protocol, MaglisPeerMeta, MaglisGate
│   └── network/
│       ├── maglis_audio.dart         # Shared mic, echo toggle & remote voice playback
│       ├── maglis_config.dart        # Dynamic relay & ICE config loader (with TURN refresh)
│       ├── maglis_link.dart          # Per-peer WebRTC link, glare-free offer/ICE state machine
│       ├── maglis_media_helper.dart  # Tajweed audio constraints & Opus SDP munging
│       ├── maglis_relay.dart         # Single WebSocket relay client
│       ├── maglis_relay_fleet.dart   # 4 public Nostr relays + Cloudflare reserve orchestration
│       ├── maglis_signal.dart        # secp256k1 identity, ECDH/HMAC/AES-GCM sealing & Nostr signing
│       ├── maglis_speaking.dart      # Audio-level speaker detection
│       └── maglis_video.dart         # Adaptive camera & screen share capture/limits
├── meeting/meeting_store.dart   # Persisted display name, history & recurring schedules
├── mushaf/                      # qvp_flutter vector pages, MushafLive layers & tap zones
└── ui/
    ├── zoom/                    # Home, pre-join, session stage, sheets, door & Mushaf strip
    ├── widgets/                 # Banners, dialogs, tajweed rules, mistake log, voice search
    └── design/                  # Themes & visual tokens

maglis_relay/                    # Cloudflare Worker Durable Object reserve relay & fleet config
assets/                          # quran_words.json, pages.tar.xz, fonts, audio_timings/husary/
test/                            # 42 unit, protocol, simulator, network, Mushaf & UI tests
```

---

## Localization

Supports **14 languages** with automatic RTL/LTR direction and locale-specific digits (`lib/l10n/app_language.dart`):

`ar` العربية · `en` English · `id` Bahasa Indonesia · `ms` Bahasa Melayu · `ur` اردو · `fa` فارسی · `tr` Türkçe · `bn` বাংলা · `hi` हिन्दी · `fr` Français · `es` Español · `pt` Português · `de` Deutsch · `ru` Русский

---

## Getting Started

### Prerequisites
- **Flutter** `>=3.44.0`
- **Dart SDK** `^3.11.0`

### Install & Run
```bash
flutter pub get
```

The `quran_tarteel` engine reads its Quran Lab SDK key from `--dart-define` (keys are gitignored and never committed):

| Flag | Purpose |
|---|---|
| `QURANLAB_KEY` | Mobile release builds |
| `QURANLAB_KEY_DEV` | Mobile debug / profile builds |
| `QURANLAB_KEY_DESKTOP` | Desktop builds (Windows) |
| `QURANLAB_KEY_WEB` | Web builds |

With all of them in a gitignored `quranlab.json`, one flag fits every platform (`.vscode/launch.json` passes it too). Without a key the record button can only say that reciting cannot start:

```bash
flutter run --dart-define-from-file=quranlab.json
```

Or one at a time:

```bash
# Mobile (debug)
flutter run --dart-define=QURANLAB_KEY_DEV=your_key_here

# Windows
flutter run -d windows --dart-define=QURANLAB_KEY_DESKTOP=your_key_here

# Web
flutter run -d chrome --dart-define=QURANLAB_KEY_WEB=your_key_here
```

### Analyze & Test
```bash
flutter analyze --no-fatal-infos lib test
flutter test
```

The test suite includes 42 files covering the Maglis protocol, cryptographic identity, bandwidth/video gating, connectivity & relay fleet, door/waiting room, hands-free mode, highlighting, Mushaf rendering, localization, and UI flows (with a full in-memory network simulator in `test/maglis_simulator.dart`).

> On Linux CI, Mushaf tests require `QVP_LIB` pointing to `libqvp_ffi.so` inside the `qvp_flutter` package — see [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml).

---

## Signaling Relay (`maglis_relay/`)

The reserve Cloudflare Worker Durable Object relay and dynamic relay/STUN/TURN fleet config live in [`maglis_relay/`](maglis_relay/README.md). See [`maglis_relay/README.md`](maglis_relay/README.md) for deployment, TURN key setup, and updating `maglis_config.json`.

---

## For the Sake of Allah Alone (في سبيل الله سبحانه وتعالى وحده)

### **وَمَا أَسْأَلُكُمْ عَلَيْهِ مِنْ أَجْرٍ إِنْ أَجْرِيَ إِلَّا عَلَىٰ رَبِّ الْعَالَمِينَ**
> *“And I do not ask you for it any payment. My payment is only from the Lord of the worlds.”*

This project and its source code are dedicated solely for the sake of Allah alone:

1. **100% Free for All Users**:
   This software is freely available to all Muslims and developers worldwide without charge.
2. **Strict Non-Commercialization**:
   It is strictly forbidden to sell this application, place it behind paid subscriptions, paywalls, or in-app ads, or extract financial revenue from it.
3. **Educational Practice Aid**:
   This engine is an algorithmic revision assistant for personal practice and self-testing. It does not replace direct recitation and verification before qualified teachers and scholars.

---

<div align="center">

*Alhamdulillah (الحمد لله والشكر لله تعالى)*

**هذا من فضل ربي - ربنا تقبل منا إنك أنت السميع العليم**

</div>
