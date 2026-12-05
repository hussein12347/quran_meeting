/// Line parsing: turns the ayah segments of a page line into an ordered list
/// of renderable QCF glyphs, preserving logical word indices for taps and
/// highlights.
///
/// This is the package's word-table builder: like the page tables Quran
/// Engine builds when it loads a page file, each parsed line records which
/// glyph belongs to which logical word of which ayah, so rendering, word
/// taps and highlights all read the same table.
library;

import '../models/quran_page.dart';

/// Matches Quranic symbol marks (sajdah, rub el hizb, ...) inside a word.
final RegExp _symbolPattern = RegExp('[\\u06D6-\\u06DC\\u06DE\\u06E9]');

/// Splits Arabic text into logical words.
final RegExp _wordSplitPattern = RegExp(r'\s+');

/// Matches tokens made only of digits or decorative symbols. These are not
/// counted as logical words and are not tappable.
final RegExp _digitsOnlyPattern = RegExp(
  '^[\\d٠-٩۩۞ۤ\\u06D6-\\u06DC\\u06DE\\u06E4\\u06E9]+\$',
);

/// One renderable glyph (or space) within an ayah.
class ParsedWordData {
  /// The exact QCF character to render.
  final String text;

  /// Whether this entry is a space or zero-width space.
  final bool isSpace;

  /// Whether this entry is a decorative symbol (sajdah mark, ...).
  final bool isSymbol;

  /// The zero-based index of the logical word this glyph belongs to, or
  /// `null` for spaces and trailing symbols.
  final int? wordIndex;

  /// The original logical word, or `null` for spaces and trailing symbols.
  final String? logicalWord;

  /// Creates a [ParsedWordData].
  const ParsedWordData({
    required this.text,
    this.isSpace = false,
    this.isSymbol = false,
    this.wordIndex,
    this.logicalWord,
  });
}

/// The parsed form of one ayah on a line: its glyphs plus the optional
/// end-of-verse glyph.
class ParsedAyahData {
  /// The 1-based surah number.
  final int surahNumber;

  /// The 1-based ayah number within the surah.
  final int ayahNumber;

  /// The ordered glyphs of this ayah.
  final List<ParsedWordData> words;

  /// The QCF end-of-verse glyph, or `null` when absent.
  final String? glyph;

  /// Creates a [ParsedAyahData].
  const ParsedAyahData({
    required this.surahNumber,
    required this.ayahNumber,
    required this.words,
    this.glyph,
  });
}

/// Signature of the glyph lookup used while parsing. Given
/// (`surahNumber`, `ayahNumber`) it returns the QCF end-of-verse glyph.
typedef AyahGlyphLookup = String Function(int surahNumber, int ayahNumber);

/// Parses [line] into renderable [ParsedAyahData].
///
/// This is a pure function, safe to run inside any isolate. [glyphLookup]
/// resolves the end-of-verse glyph for each ayah. [startingWordIndices]
/// supplies the initial logical word index per `"surah-ayah"` key (used when
/// an ayah spans several lines); when `null`, indexing starts from 0.
///
/// Ayahs are emitted in reverse order because lines render right-to-left.
List<ParsedAyahData> parseQuranLine(
  Line line,
  Map<String, int>? startingWordIndices,
  AyahGlyphLookup glyphLookup,
) {
  final result = <ParsedAyahData>[];

  for (final ayah in line.ayahs.reversed) {
    final plainText = ayah.ayah.replaceAll('\n', ' ').trim();
    final logicalWords = plainText
        .split(_wordSplitPattern)
        .where((w) => w.isNotEmpty && !_digitsOnlyPattern.hasMatch(w))
        .toList();

    final rawQcf = ayah.qcfData.replaceAll('\n', '').trimRight();
    final glyph = glyphLookup(ayah.surahNumber, ayah.ayahNumber);
    final hasGlyph = rawQcf.endsWith(glyph);
    final body =
        hasGlyph ? rawQcf.substring(0, rawQcf.length - glyph.length) : rawQcf;

    final ayahKey = '${ayah.surahNumber}-${ayah.ayahNumber}';
    var wordIndex = startingWordIndices?[ayahKey] ?? 0;

    final words = <ParsedWordData>[];
    var qcfIndex = 0;

    for (var i = 0; i < logicalWords.length; i++) {
      final logicalWord = logicalWords[i];
      final symbolCount = _symbolPattern.allMatches(logicalWord).length;
      final glyphsNeeded = 1 + symbolCount;

      for (var k = 0; k < glyphsNeeded; k++) {
        // Emit spaces / zero-width spaces that precede this glyph.
        while (qcfIndex < body.length &&
            (body[qcfIndex] == ' ' || body[qcfIndex] == '​')) {
          words.add(ParsedWordData(text: body[qcfIndex], isSpace: true));
          qcfIndex++;
        }
        if (qcfIndex >= body.length) break;

        final char = body[qcfIndex];
        final bool isSymbol;
        if (logicalWord.startsWith('۞') || logicalWord.startsWith('۩')) {
          isSymbol = k == 0;
        } else {
          isSymbol = k > 0;
        }

        words.add(
          ParsedWordData(
            text: char,
            wordIndex: wordIndex,
            logicalWord: logicalWord,
            isSymbol: isSymbol,
          ),
        );
        qcfIndex++;
      }
      wordIndex++;
    }

    // Any remaining characters are trailing symbols or spaces.
    while (qcfIndex < body.length) {
      final char = body[qcfIndex];
      words.add(
        ParsedWordData(
          text: char,
          isSpace: char == ' ' || char == '​',
          isSymbol: true,
        ),
      );
      qcfIndex++;
    }

    result.add(
      ParsedAyahData(
        surahNumber: ayah.surahNumber,
        ayahNumber: ayah.ayahNumber,
        words: words,
        glyph: hasGlyph ? glyph : null,
      ),
    );
  }

  return result;
}
