/// qcf_quran_plus: an offline Quran rendering and data package for Flutter,
/// built the [Quran Engine](https://github.com/quran-ws/quran-engine) way.
///
/// The mushaf is drawn from **vector page outlines**, not fonts: each of the
/// 604 pages is a small `QVP1` file that a pure-Dart decoder reads, exactly
/// as the engine specifies. Words, lines, ayah markers and surah titles are
/// outlines with a role, so colour, dark mode, highlights and hit testing
/// are computed from the page tables.
///
/// The public usage API is a drop-in match for `qcf_quran_plus`: same
/// widgets, models and helper functions, so code written against that
/// package compiles and runs unchanged. `QcfFontLoader` is kept as an
/// adapter (there are no fonts to load; it loads page files instead).
///
/// Engine layers, all pure Dart (no FFI, no native code):
///
/// * [QvpPage] / [decodeQvpPage]: the QVP1 page decoder.
/// * [PageInkStore]: loads pages on demand (bundled, disk cache, CDN).
/// * [MushafAtlas]: the whole-mushaf index (pages, surahs, juz, quarters).
/// * [SearchFold]: the quran.ws search fold, conformance tested.
/// * [QuranHitTest]: gap-aware word hit testing.
/// * [StyleEngine]: the layered style stack behind highlights.
///
/// Quick start:
/// ```dart
/// await QcfQuranPlus.init(onProgress: (p) => print(p));
/// // then use QuranPageView / QuranSurahListView and the helpers below.
/// ```
library;

import 'src/data/quran_store.dart';
import 'src/engine/search_fold.dart';
import 'src/services/quran_repository.dart';
import 'src/utils/qcf_font_loader.dart';

// ---------------------------------------------------------------------------
// Widgets
// ---------------------------------------------------------------------------
export 'src/widgets/quran_page_view.dart';
export 'src/widgets/quran_surah_list_view.dart';
export 'src/widgets/surah_header_widget.dart';
export 'src/widgets/basmallah_widget.dart';
export 'src/widgets/quran_line.dart';
export 'src/widgets/ayah_ink_text.dart';
export 'src/widgets/ayah_marker.dart';
export 'src/widgets/letter_highlight.dart';
export 'src/widgets/tajweed_legend.dart';

// ---------------------------------------------------------------------------
// Models
// ---------------------------------------------------------------------------
export 'src/models/ayah.dart';
export 'src/models/surah.dart';
export 'src/models/quran_page.dart';
export 'src/models/highlight_verse.dart';
export 'src/models/highlight_word.dart';
export 'src/models/quran_constants.dart';

// ---------------------------------------------------------------------------
// Engine (Quran Engine architecture, pure Dart)
// ---------------------------------------------------------------------------
export 'src/engine/atlas.dart';
export 'src/engine/search_fold.dart';
export 'src/engine/hit_test.dart';
export 'src/engine/style_layers.dart';
export 'src/engine/page_model.dart';
export 'src/engine/qvp_page.dart';
export 'src/engine/qvp_paint.dart' show InkPage;
export 'src/engine/ink_layout.dart';
export 'src/services/page_ink_store.dart';

// ---------------------------------------------------------------------------
// Services & utilities
// ---------------------------------------------------------------------------
export 'src/services/quran_repository.dart';
export 'src/utils/quran_text_styles.dart';

// Tajweed (ported from qcf_quran_lite)
export 'src/tajweed/tajweed_rule.dart';
export 'src/tajweed/tajweed_annotator.dart';
export 'src/tajweed/mushaf_colors.dart';
export 'src/tajweed/tajweed_api.dart';
export 'src/tajweed/tajweed_settings.dart';
export 'src/tajweed/tajweed_words.dart' show splitAyahWords;
export 'src/engine/tajweed_ink.dart';
export 'src/utils/qcf_font_loader.dart';

// ---------------------------------------------------------------------------
// Quran statistics & constants
// ---------------------------------------------------------------------------

/// Total pages in the standard Madani mushaf.
const int totalPagesCount = 604;

/// Total number of Makki surahs.
const int totalMakkiSurahs = 89;

/// Total number of Madani surahs.
const int totalMadaniSurahs = 25;

/// Total number of ajzaa.
const int totalJuzCount = 30;

/// Total number of surahs.
const int totalSurahCount = 114;

/// Total number of ayahs.
const int totalVerseCount = 6236;

// ---------------------------------------------------------------------------
// Raw data access (populated by [QuranRepository.ensureLoaded] /
// [QcfQuranPlus.init]).
// ---------------------------------------------------------------------------

/// The full verse-by-verse dataset (6,236 entries).
List<dynamic> get quran => QuranStore.instance.quran;

/// Per-page surah ranges for all 604 pages.
List<dynamic> get pageData => QuranStore.instance.pageData;

/// Metadata for all 114 surahs.
List<dynamic> get surah => QuranStore.instance.suwar;

/// Another name for [surah] (the old README called the list `suwar`).
List<dynamic> get suwar => QuranStore.instance.suwar;

/// Juz boundaries (30 entries).
List<Map<String, dynamic>> get juz => QuranStore.instance.juzs;

/// Quarter (Rub el Hizb) boundaries (240 entries).
List<Map<String, int>> get quarters => QuranStore.instance.quarters;

// ---------------------------------------------------------------------------
// Internal helpers
// ---------------------------------------------------------------------------

void _requireSurah(int surahNumber) {
  if (surahNumber < 1 || surahNumber > totalSurahCount) {
    throw ArgumentError.value(
      surahNumber,
      'surahNumber',
      'must be between 1 and 114',
    );
  }
}

void _requirePage(int pageNumber) {
  if (pageNumber < 1 || pageNumber > totalPagesCount) {
    throw ArgumentError.value(
      pageNumber,
      'pageNumber',
      'must be between 1 and 604',
    );
  }
}

/// Western digit to Eastern Arabic-Indic digit.
String _toArabicDigits(int number) {
  const digits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
  return number.toString().split('').map((d) {
    final code = d.codeUnitAt(0) - 48;
    return (code >= 0 && code <= 9) ? digits[code] : d;
  }).join();
}

// ---------------------------------------------------------------------------
// Page & surah metadata (answered from the atlas index)
// ---------------------------------------------------------------------------

/// Returns the raw surah-range list for [pageNumber] (1-604).
List<dynamic> getPageData(int pageNumber) {
  _requirePage(pageNumber);
  return QuranStore.instance.pageData[pageNumber - 1] as List<dynamic>;
}

/// Returns how many surah sections appear on [pageNumber].
int getSurahCountByPage(int pageNumber) {
  _requirePage(pageNumber);
  return (QuranStore.instance.pageData[pageNumber - 1] as List).length;
}

/// Returns how many ayahs appear on [pageNumber].
int getVerseCountByPage(int pageNumber) {
  _requirePage(pageNumber);
  var total = 0;
  for (final section in QuranStore.instance.pageData[pageNumber - 1] as List) {
    final map = section as Map;
    final start = (map['start'] as num).toInt();
    final end = (map['end'] as num).toInt();
    total += end - start + 1;
  }
  return total;
}

/// Returns the transliterated name of [surahNumber] (e.g. `Al Fatiha`).
String getSurahName(int surahNumber) {
  _requireSurah(surahNumber);
  return QuranRepository.instance.atlas.surah(surahNumber).name;
}

/// Returns the English meaning of [surahNumber] (e.g. `The Opening`).
String getSurahNameEnglish(int surahNumber) {
  _requireSurah(surahNumber);
  return QuranRepository.instance.atlas.surah(surahNumber).english;
}

/// Returns the Arabic name of [surahNumber] (e.g. `الفاتحة`).
String getSurahNameArabic(int surahNumber) {
  _requireSurah(surahNumber);
  return QuranRepository.instance.atlas.surah(surahNumber).arabic;
}

/// Returns `Makkah` or `Madinah` for [surahNumber].
String getPlaceOfRevelation(int surahNumber) {
  _requireSurah(surahNumber);
  return QuranRepository.instance.atlas.surah(surahNumber).place;
}

/// Returns the ayah count of [surahNumber].
int getVerseCount(int surahNumber) {
  _requireSurah(surahNumber);
  return QuranRepository.instance.atlas.surah(surahNumber).ayahCount;
}

/// Returns the 1-based mushaf page containing (`surahNumber`, `ayaNo`).
///
/// Answered in O(1) from the atlas index.
int getPageNumber(int surahNumber, int ayaNo) {
  _requireSurah(surahNumber);
  return QuranRepository.instance.atlas.pageOf(surahNumber, ayaNo);
}

/// Returns the Juz number (1-30) containing (`surahNumber`, `ayaNo`),
/// or -1 when it cannot be mapped.
int getJuzNumber(int surahNumber, int ayaNo) {
  return QuranRepository.instance.atlas.juzOf(surahNumber, ayaNo);
}

/// Returns the quarter (Rub el Hizb) number (1-240) for
/// (`surahNumber`, `ayaNo`).
int getQuarterNumber(int surahNumber, int ayaNo) {
  return QuranRepository.instance.atlas.quarterOf(surahNumber, ayaNo);
}

// ---------------------------------------------------------------------------
// Hizb / quarter labels
// ---------------------------------------------------------------------------

String _hizbLabel(int quarterIndex0, bool isArabic) {
  final quarter = quarterIndex0 + 1;
  final hizb = ((quarter - 1) ~/ 4) + 1;
  final quarterInHizb = ((quarter - 1) % 4) + 1;
  final hizbNumber = isArabic ? _toArabicDigits(hizb) : '$hizb';
  if (isArabic) {
    switch (quarterInHizb) {
      case 1:
        return 'الحزب $hizbNumber';
      case 2:
        return 'ربع الحزب $hizbNumber';
      case 3:
        return 'نصف الحزب $hizbNumber';
      default:
        return 'ثلاثة أرباع الحزب $hizbNumber';
    }
  }
  switch (quarterInHizb) {
    case 1:
      return 'Hizb $hizbNumber';
    case 2:
      return '1/4 Hizb $hizbNumber';
    case 3:
      return '1/2 Hizb $hizbNumber';
    default:
      return '3/4 Hizb $hizbNumber';
  }
}

/// Returns the Hizb/quarter label only when a new quarter starts exactly on
/// [pageNumber]; otherwise an empty string.
String getHizbTextByPage(int pageNumber, {bool isArabic = true}) {
  _requirePage(pageNumber);
  final index = QuranRepository.instance.atlas.quarterStartingOnPage(
    pageNumber,
  );
  if (index == -1) return '';
  return _hizbLabel(index, isArabic);
}

/// Returns the currently active Hizb/quarter label for the top of
/// [pageNumber], even when the quarter started on an earlier page.
String getCurrentHizbTextForPage(int pageNumber, {bool isArabic = true}) {
  _requirePage(pageNumber);
  final index = QuranRepository.instance.atlas.quarterActiveOnPage(pageNumber);
  return _hizbLabel(index, isArabic);
}

// ---------------------------------------------------------------------------
// Verse text helpers
// ---------------------------------------------------------------------------

Map<String, dynamic> _findVerse(int surahNumber, int ayaNo) {
  for (final entry in QuranStore.instance.quran) {
    final map = entry as Map<String, dynamic>;
    if ((map['sora'] as num).toInt() == surahNumber &&
        (map['aya_no'] as num).toInt() == ayaNo) {
      return map;
    }
  }
  throw ArgumentError('No verse found for $surahNumber:$ayaNo');
}

/// Returns the text of (`surahNumber`, `ayaNo`).
///
/// When [verseEndSymbol] is `true`, the ornate end-of-verse marker with the
/// ayah number is appended.
String getVerse(int surahNumber, int ayaNo, {bool verseEndSymbol = false}) {
  final entry = _findVerse(surahNumber, ayaNo);
  var text = entry['aya_text'].toString().replaceAll('\n', ' ').trim();
  if (verseEndSymbol) {
    text = '$text ${getVerseEndSymbol(ayaNo)}';
  }
  return text;
}

/// Returns the ornate end-of-verse symbol (۝) wrapping [ayaNo].
///
/// Set [arabicNumeral] to `false` for Western digits.
String getVerseEndSymbol(int ayaNo, {bool arabicNumeral = true}) {
  return arabicNumeral ? '۝${_toArabicDigits(ayaNo)}' : '۝$ayaNo';
}

/// Returns the QCF end-of-verse glyph for (`surahNumber`, `ayaNo`) taken
/// from the Uthmani text. A lightweight, uncached lookup.
String getAyaNoQCFLite(
  int surahNumber,
  int ayaNo, {
  bool verseEndSymbol = true,
}) {
  final entry = _findVerse(surahNumber, ayaNo);
  final text = entry['aya_text_othmanic'].toString().trimRight();
  if (text.isEmpty) {
    throw ArgumentError('No QCF glyph found for $surahNumber:$ayaNo');
  }
  return text.substring(text.length - 1);
}

/// Cache for [getAyaNoQCF] so each verse glyph is computed at most once.
final Map<String, String> _verseGlyphCache = {};

/// The name the old README used for [getAyaNoQCF]. Kept so code written
/// from that README keeps working.
// ignore: non_constant_identifier_names
String getaya_noQCF(int surahNumber, int ayaNo) =>
    getAyaNoQCF(surahNumber, ayaNo);

/// Returns the QCF end-of-verse glyph for (`surahNumber`, `ayaNo`) taken
/// from the `qcfData` field, with an in-memory cache for repeated lookups.
String getAyaNoQCF(int surahNumber, int ayaNo) {
  final key = '${surahNumber}_$ayaNo';
  final cached = _verseGlyphCache[key];
  if (cached != null) return cached;

  final entry = _findVerse(surahNumber, ayaNo);
  final qcf = entry['qcfData'].toString().trimRight();
  if (qcf.isEmpty) {
    throw ArgumentError('No QCF glyph found for $surahNumber:$ayaNo');
  }
  final glyph = qcf.substring(qcf.length - 1);
  _verseGlyphCache[key] = glyph;
  return glyph;
}

// ---------------------------------------------------------------------------
// Normalization & search
// ---------------------------------------------------------------------------

/// Removes the basic Arabic diacritics (tashkeel) from [input].
String removeDiacritics(String input) {
  return input.replaceAll(RegExp('[\\u064B-\\u0652\\u0651]'), '');
}

/// Normalizes Arabic text for search and comparison: strips diacritics,
/// unifies alif / ya / ta-marbuta forms and collapses whitespace.
String normalizeArabicText(String text) {
  if (text.isEmpty) return text;
  // Strip tashkeel, superscript-alef diacritic and Quranic annotation marks.
  var out = text.replaceAll(
    RegExp('[\\u064B-\\u065F\\u0670\\u0610-\\u061A\\u06D6-\\u06ED]'),
    '',
  );
  // Includes the superscript alef (U+0671) used in the Uthmani text.
  out = out.replaceAll(RegExp('[إأآا\\u0671]'), 'ا');
  out = out.replaceAll(RegExp(r'[يى]'), 'ي');
  out = out.replaceAll('ة', 'ه');
  out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
  return out;
}

/// Quranic-text normalization: removes Quranic annotation marks, tatweel and
/// tashkeel, and unifies hamza/alif/ya/ta-marbuta variants. Use before
/// calling [searchWords] or when comparing user input with Quran text.
String normalise(String input) {
  var out = input;
  // Quranic annotation signs (U+0610..U+061A, U+06D6..U+06ED).
  out = out.replaceAll(RegExp('[\\u0610-\\u061A\\u06D6-\\u06ED]'), '');
  // Tatweel and tashkeel (U+0640, U+064B..U+065F, U+0670).
  out = out.replaceAll(RegExp('[\\u0640\\u064B-\\u065F\\u0670]'), '');
  // Letter unification.
  out = out
      .replaceAll('ؤ', 'و')
      .replaceAll('ة', 'ه')
      .replaceAll('ي', 'ى')
      .replaceAll('ئ', 'ى')
      .replaceAll('آ', 'ا')
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('\u0671', 'ا');
  return out;
}

/// Searches the Quran for [query].
///
/// Matching runs on the quran.ws search fold (see [SearchFold]), the same
/// normalization quran-engine specifies: the stored key is built from the
/// Emlaey (simple-spelling) text, one match fold is applied to both sides,
/// and matching ignores whitespace so phrase fragments like `وتلك حدود`
/// match. When the strict pass finds nothing, a flagged loose pass (bare
/// alif and hamzah dropped) runs as a second chance; the result map then
/// carries `"loose": true`.
///
/// At most [limit] results are returned. The result map is
/// `{"occurences": int, "loose": bool, "result": [{"sora": int,
/// "aya_no": int, "text": String}]}`.
Map<String, dynamic> searchWords(String query, {int limit = 50}) {
  Map<String, dynamic> empty() => {
        'occurences': 0,
        'loose': false,
        'result': <dynamic>[],
      };
  if (query.trim().isEmpty) return empty();

  final strictNeedle = SearchFold.phraseFold(query);
  if (strictNeedle.isEmpty) return empty();

  List<Map<String, dynamic>> run(String Function(String) fold, String needle) {
    final hits = <Map<String, dynamic>>[];
    for (final entry in QuranStore.instance.quran) {
      final map = entry as Map<String, dynamic>;
      // The search key is always built from the Emlaey (rasm_imlai)
      // spelling, never the Uthmani text — the omitted-alif choice is
      // orthographic, and the Emlaey spelling already records it.
      final text = map['aya_text_emlaey']?.toString() ?? '';
      if (text.isEmpty) continue;
      if (fold(text).contains(needle)) {
        hits.add({
          'sora': (map['sora'] as num).toInt(),
          'aya_no': (map['aya_no'] as num).toInt(),
          'text':
              text.replaceAll('\n', ' ').replaceAll(RegExp(r'\s+'), ' ').trim(),
        });
        if (hits.length >= limit) break;
      }
    }
    return hits;
  }

  // Strict pass.
  var result = run(SearchFold.phraseFold, strictNeedle);
  if (result.isNotEmpty) {
    return {'occurences': result.length, 'loose': false, 'result': result};
  }

  // Flagged loose fallback: bare alif and hamzah dropped on both sides.
  final looseNeedle = SearchFold.phraseLoose(query);
  if (looseNeedle.isEmpty) return empty();
  result = run(SearchFold.phraseLoose, looseNeedle);
  return {
    'occurences': result.length,
    'loose': result.isNotEmpty,
    'result': result,
  };
}

// ---------------------------------------------------------------------------
// One-call initialization
// ---------------------------------------------------------------------------

/// Top-level initializer: loads the atlas and verse records and registers
/// the fonts.
///
/// Call this once from your splash screen before opening any Quran widget:
/// ```dart
/// await QcfQuranPlus.init(onProgress: (p) => setState(() => progress = p));
/// ```
abstract final class QcfQuranPlus {
  /// Loads the Quran data and warms the first pages.
  ///
  /// * [onProgress] receives values from 0.0 to 1.0 across the whole setup.
  /// * [loadFonts] is kept for `qcf_quran_plus` compatibility. There are no
  ///   fonts: `true` decodes the bundled first pages up front, `false`
  ///   skips even that. All other pages always load on demand.
  /// * [fontMode] is kept for compatibility (see [FontStorageMode]).
  static Future<void> init({
    void Function(double progress)? onProgress,
    bool loadFonts = true,
    FontStorageMode fontMode = FontStorageMode.permanentDisk,
  }) async {
    final dataFuture = QuranRepository.instance.ensureLoaded(totalPagesCount);
    if (loadFonts) {
      await QcfFontLoader.setupFontsAtStartup(
        onProgress: onProgress ?? (_) {},
        mode: fontMode,
      );
    }
    await dataFuture;
    onProgress?.call(1.0);
  }

  /// Whether the Quran data is loaded and ready to use.
  static bool get isReady => QuranRepository.instance.isReady;
}
