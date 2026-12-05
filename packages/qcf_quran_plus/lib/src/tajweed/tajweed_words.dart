/// Splits the text of an ayah into the same logical words the readers use.
///
/// Index `i` here is the `wordIndex` that `onWordTap` reports (0-based) and
/// word `i + 1` of the vector page file. Chunks that are only a number, an
/// ayah-end sign or a stand-alone sign (the hizb sign, the sajdah sign) are
/// not words and are dropped.
List<String> splitAyahWords(String rawVerse) {
  final chunks = rawVerse
      .replaceAll('\n', ' ')
      .replaceAll('\u00a0', ' ')
      .trim()
      .split(RegExp(r'\s+'))
      .where((c) => c.isNotEmpty && !_notAWord.hasMatch(c))
      .toList();
  return chunks;
}

final RegExp _notAWord = RegExp(
  '^[\\u0660-\\u0669\\u06F0-\\u06F90-9\\u06DD\\u06DE\\u06E9]+\$',
);
