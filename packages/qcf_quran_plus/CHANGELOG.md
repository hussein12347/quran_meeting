# Changelog

## 1.0.18

- Docs only, no code change. The pub description and the README no longer say
  the package is "fully offline" out of the box: pages 1-2 are bundled, the
  other pages download on first view unless you bundle them
  (`dart run qcf_quran_plus:fetch_pages`, Mode B in the README).
- README is now in two languages: `README.md` (English) and `README.ar.md`
  (Arabic), with a language switch link at the top of each.
- New Features section in both READMEs that lists everything the package does.
- Upgrading from 0.1.x: added a heads-up that 0.1.x was offline out of the box
  and 1.x is offline once you choose Mode B.

## 1.0.17

- New: the surah reader (`QuranSurahListView`, the passage reflow) now draws
  the sajdah sign too, the way the quran-engine's passage mode does: the
  overline follows the words printed underneath it through the reflow,
  repeated and stretched on every row they span, and the ۩ closes the verse
  right after its last word, before the medallion. All 15 prostration
  verses (7:206, 13:15, 16:50, 17:109, 19:58, 22:18, 22:77, 25:60, 27:26,
  32:15, 38:24, 41:38, 53:62, 84:21, 96:19).

## 1.0.16

- New: the sajdah sign of the printed mushaf is drawn on the page view: the
  overline above the words of a prostration verse and the ۩ at its end, at
  their printed place (all 15 prostration verses, e.g. 7:206 and 22:18).
  A verse whose words wrap onto the next row keeps its printed offsets.
- Audit: every sign the page data carries is now drawn. Waqf and reading
  marks are part of the word ink and were already drawn; juz / hizb / rub'
  rosettes, ayah markers, surah banners and basmalahs as before.

## 1.0.15

- Fix: the surah banner of Al-Fatiha (and every surah shown in a short slot,
  e.g. At-Tawbah) no longer squashes the frame while the surah name overflows
  outside it. The header now scales down as one piece to fit its slot, so the
  name always stays inside the frame at any page size.
- Fix: the surah titles of An-Nisa, Al-Isra and Saba show their full name
  again. Their title files miss the hamza (the page data merged it into the
  start page's basmalah outline); the missing piece is recovered from the
  page and drawn with the name.
- Fix: An-Nisa, Al-Isra and Saba now show their own justified start-page
  basmalah like every other surah; the stray title hamza inside that outline
  is clipped out instead of falling back to the compact basmalah.

## 1.0.14

- Surah-start basmalah: each surah now shows the basmalah printed on its own
  start page (the justified one with the long kashida and that page's marks,
  e.g. the shadda mark over the ba in Al-Qadr), instead of the one compact
  basmalah of page 2 for every surah. Same letter size as before; Al-Baqarah
  keeps the compact one, and so do An-Nisa, Al-Isra and Saba whose start-page
  outline carries a stray hamza of the surah name.
- New: letter highlight, the way the quran-engine colours a single letter of
  its letter layer.
  - `letterHighlights: [LetterHighlight(surah, ayah, wordIndex, letterIndex,
    color, backgroundColor, part)]` on `QuranPageView` and `QuranSurahListView`.
    A letter is counted from 0 in the word's spelling. `part` is
    `LetterPart.all`, `body` or `marks`. Letters that the page draws joined in
    one outline are coloured separately (the outline is cut per letter).
  - `onLetterTap(surah, ayah, wordIndex, letterIndex, letter)` reports the
    letter under the finger.
  - `LetterHighlightTheme` does the same for any subtree.
  - The example app highlights the letter you tap.
- Fix: `AyahInkText` (used by `QuranSurahListView`) now honours
  `ayahMarkerBuilder` / `AyahMarkerTheme.builder` too (1.0.13 only recoloured).

## 1.0.13

- The ayah-end marker is back to the 1.0.11 look (the 1.0.12 larger, bolder
  version is removed). It stays centred on the line.
- New: the marker can be customised.
  - `ayahMarkerColor` / `ayahMarkerDarkColor` on `QuranPageView` and
    `QuranSurahListView` recolour the printed medallion and its numerals.
  - `ayahMarkerBuilder` replaces the whole medallion with your own widget. It
    gets an `AyahMarkerInfo` (surah, ayah, on-screen size, dark mode, colour)
    and is centred where the medallion was. Taps on the marker still reach
    `onVerseTap`.
  - `AyahMarkerTheme` does the same for any subtree, including a lone
    `QuranLine` or `AyahInkText`.

## 1.0.11

- Fixed signs cut off at the edge of a line (a fatha above an alef, the small
  sala mark, hamza and madda above tall letters, signs under raa and similar).
  The page lines were drawn into a cached bitmap exactly one line pitch high,
  but about 17,000 words of the mushaf have a sign that leaves their line's
  band (up to 11 units above and 9 below, a line pitch is 36), and the bitmap
  cut them. The bitmap now keeps a margin of 14 units above and below and 6
  at the sides, so nothing is cut. Layout and spacing are unchanged.

## 1.0.10

- The surah banner and the basmalah are now one group: the basmalah sits a
  fixed fraction of the banner height below it, centred, on every screen
  size (they used to sit in two separate line slots, so the gap changed with
  the screen). The group scales down together when its slot is short.
- The surah name never leaves the cartouche: its width is capped at 29% of
  the banner (the straight part of the cartouche) and its height at 74%.
  Checked with the longest names (Al-Mumtahanah and Al-Adiyat have the widest
  title ink) at 320x640, 390x844, 820x1180, 844x390 and 1440x900.

## 1.0.9

- Surah banner: it now spans the text block (96% of the width, was 84%),
  like the banner of the printed mushaf, and is capped at 900 px so it stays
  in proportion on a wide web page. The surah name is larger (up to 74% of
  the cartouche height, was 62%) so it reads at phone sizes. Checked at
  320x640, 390x844, 820x1180 (tablet), 844x390 (landscape) and 1440x900
  (web), light and dark.

## 1.0.8

- Basmalah: it was drawn at about 100 px wide inside a full line-height
  slot, so it looked tiny with a large empty band around it (surah headers on
  every page, e.g. Sad on page 453). It now takes about 45% of the page width
  and scales down to fit its slot, so it sits at a normal size right under
  the surah header. An explicit `fontSize` still behaves as before.

## 1.0.7

- Tajweed colours now follow the letters exactly. The package reads the
  letter layer of each page (`NNN.qvl`, data release v0.7.0) with a decoder
  written in plain Dart: it says which outline draws which letter, and gives
  a cut piece for every letter of a joined outline. Letters are no longer
  cut by an estimated vertical line, so a colour stops where the letter
  stops (stacked letters, ligatures and long joins included). In a sweep of
  all 604 pages every coloured word (54,752) is divided by the layer, with no
  fallback needed. Pages 1 and 2 bundle their layer; the others are fetched
  with the page and cached. `fetch_pages` downloads the layers too.
- If a layer is missing or damaged, the 1.0.6 estimate is used for that page.
- A dagger alef (and other marks the layer spells as letters) takes the
  colour of the letter it sits on.

## 1.0.6

- Tajweed rulings now come from quran-ws/quran-tajweed (CC BY 4.0), 168
  rules written by specialists, instead of only the package's own annotator.
  Their offsets are measured against another encoding of the text, so they
  are carried over letter by letter (the base letters are identical in all
  6236 ayahs). Fixes: the waw of «قَالُوٓاْ إِنَّ» is madd munfasil (it was
  lazim), qalqalah at a stop, idgham after a tanween or noon with the letter
  that takes it, madd badal, leen, and raa tarqeeq at a stop. Tafkhim now
  marks the strong cases only (ranks 1 and 2 of at-Tahhan).
- Hamzat wasl, lam shamsiyya, lam jalala and silent letters (not in the
  corpus) and raa with a sukun come from the package's own annotator.
- `tool/gen_tajweed_ws.py` rebuilds `assets/data/tajweed.json.gz`.

## 1.0.5

- Tajweed: letters that sit under one another (for example the raa under the
  kaf in ذِكۡرِنَا) are now split with a horizontal cut as well, so the raa
  takes its own colour instead of sharing it with the kaf.

## 1.0.4

- Tajweed: a letter outline that is its own piece of the page (for example the
  final noon after a waw) is coloured whole. Before, a hook of that piece that
  reached under the neighbouring letter's slice took the neighbour's colour,
  so the end of words like خالدون was half one letter, half the other.

## 1.0.3

- Tajweed: the colour boundary between two letters is now cut where the
  outline of the word is thinnest between the two letters (the join, or the
  gap of a letter that does not connect), instead of halfway between their
  marks. Letters with long tails or bowls (ق ف ن ل) no longer lose part of
  their body to the next letter.

## 1.0.2

- Performance: paging in tajweed mode is as light as normal mode. A page with
  coloured letters drew about 35% more paths plus ~200 clipped redraws on every
  frame of a swipe. The page is now drawn once into a bitmap right after it
  appears, and swiping only moves that bitmap. It is rebuilt when a highlight,
  tajweed setting, dark mode or the size changes. `InkLayoutView.bitmapCache`
  turns it off.
- The background colouring work of a page is paced to about 2 ms per frame
  instead of fixed chunks.

## 1.0.1

- Fix: highlighting a word right before or after an ayah-number ornament no
  longer tints half of the ornament. A word cell now stops at the edge of the
  ornament (the ayah band, when the ayah is highlighted, still runs under it).

## 1.0.0

This is the next major version of `qcf_quran_plus`. Public names are kept so
existing code compiles unchanged; the rendering underneath is new.

### What changed

- Pages are drawn from vector page files (decoded in pure Dart) instead of QCF
  fonts. The per-page font assets are gone, so the package is about 4 MB.
- Offline is the developer's choice. Default: pages 1-2 are bundled and the
  rest download on first view and are cached (optionally all at once with
  `PageInkStore.downloadAll`). Fully offline: run
  `dart run qcf_quran_plus:fetch_pages` in the app, add `assets/pages/` to its
  pubspec, and optionally set `PageInkStore.instance.allowNetwork = false`.
- Added: tajweed engine (23 rules, `TajweedSettings`, `TajweedLegend`,
  `TajweedAnnotator`, `getWordTajweedRules`, `getAyahTajweedRules`),
  precomputed for all 6236 ayahs.
- Added: Natlu-style highlights (soft ayah band, gap-free word cell),
  `onWordTap`, `onVerseTap`, `wordHighlights`.
- Added: speed work. Background-isolate page decode, directional prefetch,
  32-page decoded cache, parallel and lazy startup loading,
  `PageInkStore.downloadAll` / `cancelDownloadAll` / `availableOfflineCount`.
- Added: web support, `QcfQuranPlus.init()`, `suwar` (same list as `surah`) and
  `getaya_noQCF` (the old README's spelling of `getAyaNoQCF`).

### Migration from 0.1.x

Change the version to `^1.0.0`. Imports, widgets, models, helper functions and
named parameters are unchanged. Three things differ and could not be aliased:

1. **Initialize first.** The data helpers (`getVerse`, `getPageData`,
   `getJuzNumber`, `searchWords`, ...) used to work with no setup. They now need
   the data loaded, which `QcfFontLoader.setupFontsAtStartup(onProgress: ...)`
   or `QcfQuranPlus.init()` does (the page widgets load it too). Before that
   they throw a `StateError` that names the call to make.
2. **Fonts and offline.** 0.1.x was fully offline by shipping fonts. Now pages download on demand unless you bundle them (see the README, Mode B).
   Fonts: `ayahStyle` on page widgets has no effect and
   `QcfFontLoader.get*Family(page)` return the old names but nothing draws
   with them. `QuranTextStyles` still works for your own text.
3. **Tajweed shades** differ from the QCF v4 coloured fonts (they come from the
   rule engine, per letter).

## 0.1.1

- Initial release of qcf_quran_plus (QCF fonts, 604 pages offline, search,
  highlights, tajweed).
