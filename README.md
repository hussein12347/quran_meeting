<div align="center">

**بفضل الله وبرحمته - و ما اسالكم عليه اجرا ان اجري الا على رب العالمين**

<a href="https://natlu.pages.dev/">
  <img src=".github/images/banner.webp" width="100%" alt="Natlu in use. Words turn green as they are recited, a skipped word turns red, a short madd shows 0.36 s held against a target of 0.60 s, and two phones follow the same recitation in a meeting." />
</a>

# Natlu (نتلو)

**Open Quran recitation app for Android, iOS, Windows and the web. It follows your voice word by word, checks your tajweed, and works offline.**

<a href="https://play.google.com/store/apps/details?id=com.recitequran.app"><img src="web/badges/google_play.svg" height="40" alt="Get it on Google Play" /></a>
&nbsp;
<a href="https://apps.apple.com/app/id6806614841"><img src="web/badges/app_store.svg" height="40" alt="Download on the App Store" /></a>
&nbsp;
<a href="https://natlu.pages.dev/"><img src="web/badges/web_app.svg" height="40" alt="Open the web app" /></a>

</div>

Natlu is a free alternative to Tarteel, written in Flutter. You recite, and the Mushaf follows: correct words turn green, tajweed notes turn yellow, skipped or misread words turn red. All of it is recognised on the device. In the stores it is called **Recite Quran** (اتلو القران).

**No account or server is needed.** Clone it and run it: meetings, the Mushaf and the audio work at once. To follow your voice, the app needs a free [Quran Lab](https://sdk.quranlab.ai) key, for the TajweedFormer engine.

[Run it](#run-it) · [Features](#features) · [Speech engine](#speech-engine) · [Add a key](#add-the-key) · [Meetings](#meetings) · [Code map](#code-map) · [Make it yours](#make-it-yours) · [Questions](#questions)

## Run it

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.44 or later, and the tools of the platform you build for.

```sh
git clone -b quran --depth 1 https://github.com/Recite-Quran/Natlu.git
cd Natlu
flutter run
```

| Platform | Command | Minimum |
| :--- | :--- | :--- |
| Android | `flutter run`, with a phone or emulator connected | Android 7 (API 24). Following the voice needs Android 8 |
| iOS | `flutter run`, on a Mac with Xcode | iOS 15 |
| Windows | `flutter run -d windows` | Windows 10, x64 |
| Web | `flutter run -d chrome` | A current browser |

To get an APK you can install, run `flutter build apk --debug`. A release APK needs your own signing file, `android/key.properties`.

## Features

<table>
  <tr>
    <td width="25%"><img src=".github/images/hifz.webp" alt="Hidden verses in Surah Ad-Duha. Recited words have appeared in green and one skipped word is red." /></td>
    <td width="25%"><img src=".github/images/tajweed.webp" alt="Tajweed card for a mottasel madd: too short, 0.36 seconds held, target 0.60 seconds." /></td>
    <td width="25%"><img src=".github/images/mistakes.webp" alt="List of mistakes in Surah An-Naba with a Recite again button." /></td>
    <td width="25%"><img src=".github/images/meeting.webp" alt="A meeting of two people. The page follows the one who recites." /></td>
  </tr>
  <tr>
    <td align="center">Hidden verses</td>
    <td align="center">Tajweed card</td>
    <td align="center">Mistakes to repeat</td>
    <td align="center">Meeting</td>
  </tr>
</table>

- **Word tracking.** Every word is marked as you recite it. Start anywhere on the open page, without choosing an ayah first.
- **Tajweed.** Tap a yellow word to see the rule, how long you held it, how long it should be, and how to correct it.
- **Teacher.** At a mistake you hear the right word from Sheikh Mahmoud Khalil Al-Husary, repeat it, and go on. You can turn this off.
- **Hifz test.** Hide the verses. Each word appears once you recite it.
- **Voice search.** Recite part of any of the 6,236 ayahs and jump to it.
- **Mistakes list.** Words that went wrong are listed by ayah, ready to be recited again.
- **Meetings.** Up to 4 people by voice and video. One recites and every Mushaf follows.
- **Reading and listening.** All 604 Mushaf pages drawn as vectors, Al-Husary's recitation by ayah or by word, three themes and 14 languages.

### What works without internet

| Offline | Needs internet |
| :--- | :--- |
| Word tracking, tajweed, hifz test, voice search | Meetings |
| The Mushaf (bundled in the apps) | Audio that was not downloaded before |
| Audio of the surahs you downloaded | The first download of the speech model |

The web version downloads its Mushaf pages the first time they are needed.

## Speech engine

| | |
| :--- | :--- |
| Model | TajweedFormer v4, about 56 MB, downloaded once after the user agrees |
| Key | A free one from Quran Lab |
| Dart package | [`quran_tarteel`](https://pub.dev/packages/quran_tarteel), over [`quranlab_tajweedformer`](https://pub.dev/packages/quranlab_tajweedformer) |
| Checks | Words, madd, ghunnah, shaddah, letters, tashkeel, qalqalah |
| Runs on | Android 8, iOS 15, Windows 10, current browsers, always on the device |

```mermaid
flowchart LR
  mic["Microphone<br/>16 kHz mono"] --> engine["TajweedFormer"]
  engine --> events["Word events"]
  events --> page["Mushaf colours"]
  events --> teacher["Teacher"]
  events --> meeting["Meeting"]
```

Without a key, or while the engine cannot start, everything else goes on working: the Mushaf, the audio and the meetings.

## Add the key

1. Get a free key at [sdk.quranlab.ai](https://sdk.quranlab.ai). An app key belongs to one package name, so [change the app id](#make-it-yours) first.
2. Create `quranlab.json` in the project folder. Git ignores it. Fill in only the keys you have:

```json
{
  "QURANLAB_KEY_DEV": "qlk_v1_...",
  "QURANLAB_KEY": "qlk_v1_...",
  "QURANLAB_KEY_DESKTOP": "qlk_v1_...",
  "QURANLAB_KEY_WEB": "qlk_v1_..."
}
```

3. Run with it:

```sh
flutter run --dart-define-from-file=quranlab.json
```

| Name | Used for |
| :--- | :--- |
| `QURANLAB_KEY_DEV` | Android and iOS, debug and profile builds |
| `QURANLAB_KEY` | Android and iOS, release builds. Also used wherever a more specific key is missing |
| `QURANLAB_KEY_DESKTOP` | Windows |
| `QURANLAB_KEY_WEB` | Web |

The first recitation then offers to download the model. If you sign Android releases with your own `key.properties`, Gradle asks for `QURANLAB_KEY`, so that a store build cannot lose its speech engine by accident. To release without one, delete that check at the end of [`android/app/build.gradle.kts`](android/app/build.gradle.kts).

## Meetings

A meeting is a voice and video call for up to 4 people, opened with a 5-digit code or a link. There is no account, and the camera is off until you turn it on. In the code it is called *Maglis* (مجلس).

- **Direct.** Voice, pictures and word colours travel between the phones over WebRTC, which encrypts them. A TURN server passes them on when no direct connection is possible.
- **Small.** Page, place and word colours use a binary format. A recited word costs about 6 bytes.
- **Made for recitation.** Opus at 48 kHz and up to 64 kbps, with silence suppression off, so that long madds and quiet ghunnah are not cut.
- **Nothing for nothing.** Whoever is muted sends no voice (not yet on iPhone). A picture is sent only as large as it is shown, and not at all while nobody sees it.
- **Voice first.** Where the connection is too weak for both, the camera pauses for that person until there is room again.
- **No server of yours is needed.** Public Nostr relays introduce the phones to each other. A small Cloudflare Worker is the reserve.

Everyone gives a name once, before their first meeting. It is kept on the device and can be changed on the home page or, during a meeting, under People. Whoever has the code can join. The host can turn on "Ask before anyone joins" under People: newcomers then wait until they are let in, with no connection to anyone inside. The host can also remove somebody. Apps older than this feature do not know about it: one that is in the room can still connect to a newcomer.

On Android the microphone goes silent while the app is minimized. [`android/BACKGROUND_CALLS.md`](android/BACKGROUND_CALLS.md) says how to change that. To run your own relay, or to change the relay and TURN servers without an app update, see [`maglis_relay/README.md`](maglis_relay/README.md).

## Code map

| To change | Open |
| :--- | :--- |
| How a recitation starts, runs and ends | [`lib/app/recitation_orchestrator.dart`](lib/app/recitation_orchestrator.dart) |
| The interface every engine follows | [`lib/engine/recitation_engine.dart`](lib/engine/recitation_engine.dart) |
| The engine itself (TajweedFormer) | [`lib/engine/tarteel_engine.dart`](lib/engine/tarteel_engine.dart) |
| Starting from the open page without choosing an ayah | [`lib/app/hands_free_mode.dart`](lib/app/hands_free_mode.dart), [`lib/core/page_anchor.dart`](lib/core/page_anchor.dart) |
| Word colours | [`lib/core/highlighting_controller.dart`](lib/core/highlighting_controller.dart) |
| Mushaf pages | [`lib/mushaf/`](lib/mushaf), drawn by [`qvp_flutter`](https://pub.dev/packages/qvp_flutter) |
| Teacher | [`lib/teacher/teacher.dart`](lib/teacher/teacher.dart) |
| Al-Husary's audio and downloads | [`lib/audio/`](lib/audio) |
| Meetings | [`lib/maglis/`](lib/maglis), and the relay in [`maglis_relay/`](maglis_relay) |
| Texts and languages | [`lib/l10n/`](lib/l10n), one `.arb` file for each language |
| Colours and themes | [`lib/ui/design/`](lib/ui/design) |

**Your own speech engine.** Implement `RecitationEngine` and return it from the `engineFactory` of `RecitationOrchestrator`. The page, the teacher and the meetings follow the events it sends: `WordPlaced`, `WordJudged` and `CursorReanchored`.

**Checks.** CI runs these on every push to `quran`:

```sh
flutter analyze --no-fatal-infos lib test
flutter test
```

On Linux, the Mushaf tests also need `QVP_LIB`, as shown in [`deploy.yml`](.github/workflows/deploy.yml).

## Make it yours

Natlu is meant to be a starting point. Before you publish your own app, change:

1. **The app id** `com.recitequran.app`: `applicationId` in [`android/app/build.gradle.kts`](android/app/build.gradle.kts), the bundle id in Xcode, and `appId` in [`recitation_orchestrator.dart`](lib/app/recitation_orchestrator.dart) for Windows.
2. **Name and icon:** `app_name` in `android/app/src/main/res/values*/strings.xml`, `CFBundleDisplayName` in `ios/Runner/Info.plist`, and `appName` in `lib/l10n/*.arb`. For the icon, replace `assets/icon/app_icon.png` and run `dart run flutter_launcher_icons`.
3. **Meeting links:** the site in [`maglis_link_service.dart`](lib/core/maglis_link_service.dart).
4. **Relay and TURN servers:** [`maglis_config.dart`](lib/maglis/network/maglis_config.dart). The ones in this repository serve Natlu's users.

To add recitation tracking to an app you already have, use the packages alone: [`recite_quran`](https://pub.dev/packages/recite_quran) works without a key, and [`quran_tarteel`](https://pub.dev/packages/quran_tarteel) uses TajweedFormer.

## Questions

**Do I need an API key?** Only to follow a voice: word tracking, tajweed, the teacher and voice search. Meetings, the Mushaf and the audio work without one.

**Is my voice sent anywhere?** Not to be checked: recognition runs on the device. Your voice leaves it only in a meeting you joined, or if you agree to share recordings with Quran Lab. The Quran Lab SDK also sends anonymous usage counts and error reports, without audio.

**Can I trust its corrections?** Take them as help for practice. The engine makes mistakes, and does not replace a qualified teacher.

**Is this made by Tarteel?** No. Natlu is an independent project and has no connection with the company Tarteel. The package name `quran_tarteel` comes from the Arabic word ترتيل.

**Can I sell it or put ads in it?** No. See the terms below.

## Built with

| Part | Source and terms |
| :--- | :--- |
| TajweedFormer v4 | [Quran Lab](https://huggingface.co/Quran-Lab), No-Profit License. It may only be used through its SDK |
| Mushaf engine | [`qvp_flutter`](https://pub.dev/packages/qvp_flutter) by Quran.ws |
| Quran font | KFGQPC Hafs Smart, King Fahd Glorious Quran Printing Complex |
| Recitation audio | Mahmoud Khalil Al-Husary, from [everyayah.com](https://everyayah.com), with word timings from [mp3quran.net](https://mp3quran.net) |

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

*Alhamdulillah (الحمد لله والشكر لله تعالى)*

<div align="center">


**هذا من فضل ربي - ربنا تقبل منا انك انت السميع العليم**

</div>
