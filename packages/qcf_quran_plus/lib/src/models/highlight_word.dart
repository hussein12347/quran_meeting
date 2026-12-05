import 'dart:ui';

/// A request to highlight a single word inside a verse.
class WordHighlight {
  /// The surah number (1-114).
  final int surah;

  /// The ayah number within its surah.
  final int verseNumber;

  /// The zero-based logical word index within the verse.
  final int wordIndex;

  /// Optional background color behind the word.
  final Color? backgroundColor;

  /// Optional override for the word's text color.
  final Color? textColor;

  /// Creates a [WordHighlight].
  const WordHighlight({
    required this.surah,
    required this.verseNumber,
    required this.wordIndex,
    this.backgroundColor,
    this.textColor,
  });

  @override
  String toString() =>
      'WordHighlight(surah: $surah, verseNumber: $verseNumber, '
      'wordIndex: $wordIndex)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WordHighlight &&
          other.surah == surah &&
          other.verseNumber == verseNumber &&
          other.wordIndex == wordIndex &&
          other.backgroundColor == backgroundColor &&
          other.textColor == textColor);

  @override
  int get hashCode =>
      Object.hash(surah, verseNumber, wordIndex, backgroundColor, textColor);
}
