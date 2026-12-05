[العربية](README.ar.md) | **English**

# qcf_quran_plus

A Flutter package for the Quran. It draws the Madani mushaf (604 pages) from vector page files instead of QCF fonts, and keeps the public names of `qcf_quran_plus` 0.x: same widgets, models, helpers and parameters.

**About offline use.** Pages 1 and 2 are inside the package. By default every other page is downloaded the first time it is opened and kept on the device, so those pages need internet once. For a fully offline app, bundle all 604 pages with one command (see [Offline mode](#offline-mode-you-choose)). 0.1.x was offline out of the box; 1.x is offline when you choose Mode B.

## Features

**Mushaf rendering**
- The Madani mushaf drawn from vector outlines (`QVP1` page files, decoded in pure Dart on a background isolate). Sharp at any size, light and dark mode, no fonts to load.
- `QuranPageView`: swipeable pages with a two-page layout on wide screens (`enableTwoPageLayout`), `topBar`, `bottomBar`, `pageHeaderBuilder`, `pageBackgroundColor`, `quranPagesCount`, `onPageChanged`.
- Every printed sign is drawn: ayah-end medallions, surah banners, the basmalah, juz / hizb / rub' rosettes, waqf and reading marks, and the sajdah sign (overline plus the prostration mark) on all 15 prostration verses.
- Surah banner and basmalah are one group that scales to fit on any screen. Each surah shows the basmalah printed on its own start page (Al-Baqarah keeps the compact one). Custom `surahHeaderBuilder` and `basmallahBuilder` are supported.
- `QuranSurahListView`: reads one surah as flowing text (passage view) with the same ink, tajweed, highlights, markers and sajdah sign. It has an `ayahBuilder` to wrap each ayah in your own widget (audio controls, tafsir cards), plus `itemScrollController`, `itemPositionsListener` and `initialScrollIndex` for scrolling to an ayah.
- Also exported for building your own views: `QuranLine`, `AyahInkText`, `SurahHeaderWidget`, `BasmallahWidget`, `InkPage`, `PageInkStore`.

**Tajweed**
- A 23-rule tajweed engine colouring each letter (ghunnah, ikhfa, iqlab, idgham types, qalqalah, madd types, tafkhim and tarqiq, hamzat wasl, lam shamsiyya, silent letters and more). Rulings are precomputed for all 6236 ayahs, so paging stays smooth.
- Letter-exact colouring from the per-page letter layer: a colour stops where the letter stops.
- `TajweedSettings` (colour or hide any rule, natural madd, tafkhim), `TajweedLegend`, `TajweedAnnotator`, `getWordTajweedRules`, `getAyahTajweedRules`, `TajweedColoredWord`.

**Highlights and touch**
- Ayah highlights (`highlights: [HighlightVerse(...)]`): one continuous soft band per ayah.
- Word highlights (`wordHighlights`): a gap-free cell behind the word.
- Letter highlights (`letterHighlights`, `LetterHighlight`, `LetterPart.all / body / marks`) and `onLetterTap`, plus `LetterHighlightTheme` for any subtree.
- Taps and long press: `onWordTap`, `onVerseTap`, `onLongPress`, with gap-aware hit testing.
- A layered style engine, so higher layers win and removing a highlight restores exactly what was underneath.

**Customisation**
- Ayah-end marker: `ayahMarkerColor`, `ayahMarkerDarkColor`, `ayahMarkerBuilder` and `AyahMarkerTheme` (see below).
- Dark mode (`isDarkMode`), tajweed on or off (`isTajweed`), `QuranTextStyles` for your own text widgets.

**Data, search and helpers**
- Full text of 114 surahs and 6236 ayahs, with Arabic and English surah names, place of revelation, verse counts, juz, quarters and hizb labels.
- Helpers: `getVerse`, `getVerseEndSymbol`, `getAyaNoQCF` (and `getaya_noQCF`), `getPageNumber`, `getPageData`, `getJuzNumber`, `getQuarterNumber`, `getSurahName`, `getSurahNameArabic`, `getSurahNameEnglish`, `getPlaceOfRevelation`, `getVerseCount`, `getSurahCountByPage`, `getVerseCountByPage`, `getHizbTextByPage`, and the lists `quran`, `pageData`, `surah` / `suwar`, `juz`, `quarters`.
- Search: `searchWords` with Arabic normalisation that matches the quran-engine fold (both spellings of الرحمن reach the same ayahs), plus `removeDiacritics`, `normalizeArabicText`, `normalise`.

**Offline and speed**
- Two offline modes (A: on demand, B: fully bundled) with `PageInkStore.downloadAll`, `cancelDownloadAll`, `availableOfflineCount` and `allowNetwork`.
- Background-isolate decoding, directional prefetch, a 32-page decoded cache, parallel and lazy startup loading, and bitmap caching so a swipe only moves a ready picture.
- Web is supported.

## Upgrading from 0.1.x

```yaml
dependencies:
  qcf_quran_plus: ^1.0.0
```

Your imports and calls stay the same. Read "What differs" below (3 things).

> **Heads up:** 0.1.x was offline out of the box. 1.x downloads pages on demand unless you run `dart run qcf_quran_plus:fetch_pages` and set `PageInkStore.instance.allowNetwork = false` (see [Offline mode](#offline-mode-you-choose)).

## Usage

```dart
import 'package:qcf_quran_plus/qcf_quran_plus.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Same call as before. It also loads the Quran data.
  await QcfFontLoader.setupFontsAtStartup(onProgress: (p) {});
  runApp(const MyApp());
}

QuranPageView(
  pageController: controller,
  isDarkMode: false,
  isTajweed: true,
  onPageChanged: (page) {},
  highlights: [HighlightVerse(surah: 2, verseNumber: 255, page: 42, color: Colors.amber)],
);
```

`QcfQuranPlus.init()` does the same thing in one call. Helpers like `getVerse`, `getPageNumber`, `getSurahName`, `searchWords`, `getAyaNoQCF` (and the old spelling `getaya_noQCF`) are unchanged.

## What differs from 0.1.x

1. **No fonts, and the offline choice.** 0.1.x was always fully offline because the fonts were inside the package. Now it is your choice (see below): on demand by default, or bundle all pages with one command.

   Fonts: Pages are drawn from vector files, so `ayahStyle` has no effect on pages and `QcfFontLoader.get*Family(page)` returns the old names but nothing uses them. `QuranTextStyles` still works for your own text widgets. The package is much lighter (about 4 MB on pub instead of about 70 MB of fonts; choose offline mode below).
2. **Initialize before reading data.** In 0.1.x the data helpers worked without any setup. Now `getVerse`, `getPageData`, `getJuzNumber`, `searchWords` and the other helpers need the data loaded first. Calling `QcfFontLoader.setupFontsAtStartup(...)` or `QcfQuranPlus.init()` once at startup does it (the page widgets also load it). Before that, the helpers throw a `StateError` that says what to call.
3. **Tajweed colours** come from the 23-rule engine, per letter. They are not the same shades as the QCF v4 coloured fonts.

## Tajweed and highlights

```dart
TajweedSettings.instance
  ..setColor(TajweedRule.ikhfa, Colors.teal)
  ..setEnabled(TajweedRule.tafkhim, false)
  ..setIncludeNaturalMadd(true);

QuranPageView(
  pageController: controller,
  isTajweed: true,
  onWordTap: (surah, ayah, wordIndex, text) {},
  wordHighlights: [/* WordHighlight(...) */],
);
```

## Highlighting a single letter

```dart
QuranPageView(
  ...,
  letterHighlights: const [
    LetterHighlight(
      surah: 1, ayah: 2, wordIndex: 0, letterIndex: 1,   // 0-based
      color: Color(0xFFD02020),                          // ink of the letter
      backgroundColor: Color(0x33FFC107),                // optional box behind it
      part: LetterPart.all,                              // or body / marks
    ),
  ],
  onLetterTap: (surah, ayah, wordIndex, letterIndex, letter) {
    // rebuild with a new letterHighlights list
  },
)
```

This is the engine's letter layer at work: the package bundles the letter layer
of every page, finds the outlines of the letter (cutting an outline that joins
several letters) and draws only those in your colour. `QuranSurahListView`
takes the same two parameters, and `LetterHighlightTheme(highlights: ..., onLetterTap: ..., child: ...)`
styles any subtree.

## Customising the ayah-end marker

```dart
// Recolour the printed medallion (light and dark can differ)
QuranPageView(
  ...,
  ayahMarkerColor: Colors.deepOrange,
  ayahMarkerDarkColor: Colors.orange.shade200,
)

// Or replace it with your own widget
QuranPageView(
  ...,
  ayahMarkerBuilder: (context, info) => Container(
    width: info.size.width,
    height: info.size.width,
    alignment: Alignment.center,
    decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.amber),
    child: Text('${info.ayah}'),
  ),
)
```

`QuranSurahListView` takes the same three parameters. To style a subtree (a
lone `QuranLine` or `AyahInkText`) wrap it in `AyahMarkerTheme(color: ..., darkColor: ..., builder: ..., child: ...)`.
`AyahMarkerInfo` carries `surah`, `ayah`, `size` (the medallion's on-screen
size), `isDark` and `color`. Your widget is centred where the medallion was.

## Offline mode: you choose

The package is small (about 4 MB on pub). Pages 1 and 2 are inside it. For the other 602 pages you pick one of two modes. Your code does not change between them.

**Mode A: on demand (default, nothing to do).** Each page is downloaded the first time it is opened and kept on the device. Small app. Needs internet for pages the user has not opened yet.

```dart
// Optional: let the user fetch everything later for offline use (about 79 MB).
final store = PageInkStore.instance;
await store.downloadAll(onProgress: (done, total) {});   // store.cancelDownloadAll() to stop
final offline = await store.availableOfflineCount();     // pages that work without internet
```

**Mode B: fully offline, bundled in your app.** Zero network, ever. Your app grows by about 79 MB.

```bash
# 1. in your app folder
dart run qcf_quran_plus:fetch_pages        # copies the 604 files into assets/pages/
```
```yaml
# 2. pubspec.yaml of your app (once)
flutter:
  assets:
    - assets/pages/
```
```dart
// 3. optional: make sure nothing ever touches the network
PageInkStore.instance.allowNetwork = false;
```

Lookup order for a page: memory, then the app or package assets, then the disk cache, then the CDN (only when `allowNetwork` is true, which is the default). `fetch_pages` options: `--out=DIR`, `--from=N --to=N`, `--parallel=N`, `--base=URL` (your own mirror).

## How it renders

Each of the 604 pages is a small `QVP1` file (`NNN.qvp`), decoded in pure Dart on a background isolate. Words, lines, ayah markers and surah titles are outlines with a role, so colour, dark mode, highlights and hit testing come from the page tables.

## Data and licence

Page vectors come from the quran-engine data release (Madani Hafs text by KFGQPC via quran-svg-elements). Their terms are in the quran-engine repository (`LICENSE`, `docs/DATA.md`). KFGQPC-derived data is redistributable, but that does not cover printing. Tajweed rulings use quran-ws/quran-tajweed (CC BY 4.0). The package code is under this repo's `LICENSE` (MIT).

## Tests

`flutter test` runs the decoder against real pages (set `QVP_DIR` to a folder with all 604 `NNN.qvp` to check them all), widget tests, tajweed tests, and the original data tests. `tool/gen_tajweed.dart` regenerates the precomputed tajweed asset; `dart run qcf_quran_plus:fetch_pages` downloads the page files.
