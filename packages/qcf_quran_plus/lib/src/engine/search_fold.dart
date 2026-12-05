/// The quran.ws search fold, ported to pure Dart from
/// [Quran Engine](https://github.com/quran-ws/quran-engine)
/// (`docs/SEARCH-FOLD.md`, `conformance/search-fold.json`).
///
/// Three functions, applied exactly as the spec states:
///
/// * [searchKey] — index time, stored: strip the mark and formatting
///   categories, fold nothing. Built from the `rasm_imlai` (Emlaey) spelling,
///   never the `rasm_uthmani`, because the omitted-alif choice is
///   orthographic, not mechanical.
/// * [matchFold] — applied to BOTH sides at match time: strip, then map
///   alif/ya/ta-marbuta/hamzah-seat variants and Arabic-Indic digits.
/// * [looseKey] — fallback only, results flagged: [matchFold] minus bare
///   alif and hamzah. Run only when the strict pass returns nothing.
///
/// Dart has no Unicode general-category API, so the categories of the spec
/// (Mn, Me, Lm, Sk, So, Cf) are implemented as explicit code-point ranges
/// covering the Arabic block and the format characters the spec names. The
/// spec's NFKC step is a verified no-op on the Hafs corpus (it folds Arabic
/// presentation forms, which the corpus does not contain), so it is omitted
/// and noted here.
library;

/// The quran.ws search fold.
abstract final class SearchFold {
  // Marks and format characters, by Unicode general category:
  //   Mn  0610-061A, 064B-065F, 0670, 06D6-06ED, 08D3-08FF
  //   Me  20DD-20E0, 20E2-20E4 (enclosing; none occur in the corpus)
  //   Lm  0640 (tatweel)
  //   Sk  005E, 0060, 00A8, 00AF, 00B4, 00B8 (none occur in the corpus)
  //   So  06DE, 06E9 (inside 06D6-06ED), 061F is Po (kept)
  //   Cf  00AD, 200C-200F, 202A-202E, 2066-2069, FEFF
  static final RegExp _stripped = RegExp(
    '[\\u0610-\\u061A\\u064B-\\u065F\\u0670\\u06D6-\\u06ED\\u08D3-\\u08FF'
    '\\u20DD-\\u20E0\\u20E2-\\u20E4'
    '\\u0640'
    '\\u00AD\\u200C-\\u200F\\u202A-\\u202E\\u2066-\\u2069\\uFEFF]',
  );

  static final RegExp _whitespace = RegExp(r'\s+');

  /// Letter mapping of the spec's §4.2, a single pass with no rule feeding
  /// another. Bare hamzah U+0621 is kept: it is a letter a user types.
  static const Map<int, int> _letterMap = {
    0x0671: 0x0627, // ٱ → ا (hamzat al wasl)
    0x0623: 0x0627, // أ → ا
    0x0625: 0x0627, // إ → ا
    0x0622: 0x0627, // آ → ا
    0x0649: 0x064A, // ى → ي
    0x0626: 0x064A, // ئ → ي
    0x0624: 0x0648, // ؤ → و
    0x0629: 0x0647, // ة → ه
  };

  static String _strip(String text) => text.replaceAll(_stripped, '');

  static String _collapse(String text) =>
      text.replaceAll(_whitespace, ' ').trim();

  /// §4.1 — index time, stored. Strips the mark and formatting categories
  /// and collapses whitespace; folds nothing. The input is the `rasm_imlai`
  /// spelling wherever the mushaf has one.
  static String searchKey(String text) => _collapse(_strip(text));

  /// §4.2 — applied to BOTH the stored key and the query at match time.
  /// Strips first (step 2 precedes step 3 in the spec: a mark sitting
  /// between a bearer and its hamzah would otherwise block the letter map),
  /// then maps letters and folds Arabic-Indic digits to ASCII.
  static String matchFold(String text) {
    final stripped = _strip(text);
    final buffer = StringBuffer();
    for (final unit in stripped.codeUnits) {
      if (unit >= 0x0660 && unit <= 0x0669) {
        buffer.writeCharCode(0x30 + unit - 0x0660);
      } else if (unit >= 0x06F0 && unit <= 0x06F9) {
        buffer.writeCharCode(0x30 + unit - 0x06F0);
      } else {
        buffer.writeCharCode(_letterMap[unit] ?? unit);
      }
    }
    return _collapse(buffer.toString());
  }

  /// §4.3 — fallback only, results flagged. [matchFold], then drop bare
  /// alif and hamzah. Deliberately lossy: it merges word groups such as
  /// كاتب/كتاب/كتب, so it runs only when the strict pass returns nothing.
  static String looseKey(String text) {
    final folded = matchFold(text);
    final buffer = StringBuffer();
    for (final unit in folded.codeUnits) {
      if (unit == 0x0627 || unit == 0x0621) continue; // ا ، ء
      buffer.writeCharCode(unit);
    }
    return _collapse(buffer.toString());
  }

  /// Folds a query or an index entry for a phrase match: [matchFold] with
  /// all whitespace removed, so a typed fragment matches across word
  /// boundaries of the stored text.
  static String phraseFold(String text) =>
      matchFold(text).replaceAll(_whitespace, '');

  /// The loose form of [phraseFold], for the flagged fallback pass.
  static String phraseLoose(String text) =>
      looseKey(text).replaceAll(_whitespace, '');
}
