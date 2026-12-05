/// The per-page model builder: turns one page's layout file into the page's
/// in-memory tables.
///
/// This mirrors what [Quran Engine](https://github.com/quran-ws/quran-engine)
/// does when it loads a page file (`NNN.qvp`): the engine reads the page's
/// compact records and indexes them — which word belongs to which line and
/// ayah, and where each line sits — and then holds those tables in memory.
/// Here the page file (`assets/data/pages/pNNN.json.gz`) holds the line and
/// segment structure; the verse text is resolved from the verses store, and
/// the builder produces the page's lines, per-line word offsets, parsed
/// render lines (the word tables used for taps and highlights) and the surah
/// header line indices.
library;

import '../models/ayah.dart';
import '../models/quran_page.dart';
import '../services/parsed_quran_data.dart';

/// Everything one loaded page holds in memory.
class QuranPageData {
  /// The render model: ayahs and visual lines.
  final QuranPage page;

  /// Per-line logical word offsets, keyed by `"surah-ayah"`.
  final Map<int, Map<String, int>> wordOffsets;

  /// The parsed render lines (glyph/word tables), by line index.
  final Map<int, List<ParsedAyahData>> parsedLines;

  /// The line indices that start a new surah.
  final Set<int> headerLineIndices;

  /// Creates a [QuranPageData].
  const QuranPageData({
    required this.page,
    required this.wordOffsets,
    required this.parsedLines,
    required this.headerLineIndices,
  });
}

/// Resolves the base [Ayah] record of (`surah`, `ayah`) from the verses
/// store.
typedef VerseLookup = Ayah Function(int surah, int ayah);

/// Resolves the QCF end-of-verse glyph of (`surah`, `ayah`).
typedef GlyphLookup = String Function(int surah, int ayah);

final RegExp _wordSplit = RegExp(r'\s+');
final RegExp _digitsOnly = RegExp(
  '^[\\d٠-٩۩۞ۤ\\u06D6-\\u06DC\\u06DE\\u06E4\\u06E9]+\$',
);

/// Builds the in-memory tables of [pageNumber] from its decoded [layout]
/// (the content of `pNNN.json.gz`).
QuranPageData buildQuranPageData({
  required int pageNumber,
  required Map<String, dynamic> layout,
  required VerseLookup verseLookup,
  required GlyphLookup glyphLookup,
}) {
  final page = QuranPage(pageNumber: pageNumber, ayahs: [], lines: []);
  page.hizb = (layout['hizb'] as num?)?.toInt();
  page.hasSajda = layout['sajda'] == true;
  page.numberOfNewSurahs = (layout['ns'] as num?)?.toInt() ?? 0;

  final wordOffsets = <int, Map<String, int>>{};
  final parsedLines = <int, List<ParsedAyahData>>{};
  final runningCounts = <String, int>{};
  final seenPageAyahs = <String>{};
  final seenSurahHeaders = <int>{};
  final headerLineIndices = <int>{};

  final linesJson = layout['lines'] as List<dynamic>;
  for (var lineIndex = 0; lineIndex < linesJson.length; lineIndex++) {
    final segments = <Ayah>[];
    for (final ref in linesJson[lineIndex] as List<dynamic>) {
      final list = ref as List<dynamic>;
      final surah = (list[0] as num).toInt();
      final ayahNumber = (list[1] as num).toInt();
      final segmentIndex = (list[2] as num).toInt();
      final centered = (list[4] as num).toInt() == 1;

      final base = verseLookup(surah, ayahNumber);
      final parts = base.ayah.split('\n');
      final othmanicParts = base.othmanicAyah.split('\n');
      final qcfParts = base.qcfData.split('\n');

      final textPart = parts[segmentIndex].trim();
      final othmanicPart = segmentIndex < othmanicParts.length
          ? othmanicParts[segmentIndex].trim()
          : textPart;
      final qcfPart = segmentIndex < qcfParts.length
          ? qcfParts[segmentIndex].trim()
          : textPart;

      final segment = Ayah.segment(
        ayah: base,
        text: textPart,
        othmanicText: othmanicPart,
        qcfSegment: qcfPart,
        plainText: textPart,
        centered: centered,
      );
      segments.add(segment);
      if (seenPageAyahs.add('${surah}_$ayahNumber')) {
        page.ayahs.add(base);
      }
    }

    final line = Line(segments);
    page.lines.add(line);

    if (segments.isNotEmpty &&
        segments.first.ayahNumber == 1 &&
        seenSurahHeaders.add(segments.first.surahNumber)) {
      headerLineIndices.add(lineIndex);
    }

    final lineOffsets = <String, int>{};
    for (final segment in segments) {
      final key = '${segment.surahNumber}-${segment.ayahNumber}';
      final offset = runningCounts[key] ?? 0;
      lineOffsets[key] = offset;

      final wordCount = segment.ayah
          .split(_wordSplit)
          .where((w) => w.isNotEmpty && !_digitsOnly.hasMatch(w))
          .length;
      runningCounts[key] = offset + wordCount;
    }
    wordOffsets[lineIndex] = lineOffsets;

    parsedLines[lineIndex] = parseQuranLine(line, lineOffsets, glyphLookup);
  }

  return QuranPageData(
    page: page,
    wordOffsets: wordOffsets,
    parsedLines: parsedLines,
    headerLineIndices: headerLineIndices,
  );
}
