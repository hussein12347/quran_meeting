import 'package:flutter/widgets.dart';

import '../engine/letter_geometry.dart';

export '../engine/letter_geometry.dart' show LetterPart;

/// Highlights one letter of one word, the way the quran-engine colours a
/// single letter of its letter layer (`Sel.letter(word, letter, part)`).
///
/// A letter is a letter of the word's spelling, counted from 0 in reading
/// order (right to left), the same letters the tajweed colouring uses. Its
/// ink is coloured even where the page draws it joined to its neighbours in
/// one outline (the outline is cut per letter). Needs the page's letter layer
/// (`.qvl`), which the package bundles for all 604 pages.
///
/// ```dart
/// QuranPageView(
///   ...,
///   letterHighlights: const [
///     // 3rd letter of the 2nd word of Al-Fatiha 1:2, in red, with a pale box
///     LetterHighlight(
///       surah: 1, ayah: 2, wordIndex: 1, letterIndex: 2,
///       color: Color(0xFFD02020),
///       backgroundColor: Color(0x33FFC107),
///     ),
///   ],
///   onLetterTap: (surah, ayah, wordIndex, letterIndex, letter) { ... },
/// )
/// ```
@immutable
class LetterHighlight {
  /// The surah.
  final int surah;

  /// The ayah.
  final int ayah;

  /// The 0-based word of the ayah (the index [onWordTap] reports).
  final int wordIndex;

  /// The 0-based letter of the word, in spelling order.
  final int letterIndex;

  /// Colour of the letter's ink. Null leaves the ink as it is.
  final Color? color;

  /// Colour of a box drawn behind the letter. Null draws no box.
  final Color? backgroundColor;

  /// Which ink of the letter [color] applies to.
  final LetterPart part;

  /// Creates a [LetterHighlight].
  const LetterHighlight({
    required this.surah,
    required this.ayah,
    required this.wordIndex,
    required this.letterIndex,
    this.color,
    this.backgroundColor,
    this.part = LetterPart.all,
  });

  @override
  bool operator ==(Object other) =>
      other is LetterHighlight &&
      other.surah == surah &&
      other.ayah == ayah &&
      other.wordIndex == wordIndex &&
      other.letterIndex == letterIndex &&
      other.color == color &&
      other.backgroundColor == backgroundColor &&
      other.part == part;

  @override
  int get hashCode => Object.hash(
      surah, ayah, wordIndex, letterIndex, color, backgroundColor, part);
}

/// Called when a letter is tapped: surah, ayah, 0-based word, 0-based letter
/// and the letter's character.
typedef LetterTapCallback = void Function(
    int surah, int ayah, int wordIndex, int letterIndex, String letter);

/// Letter highlights and the letter tap callback for every Quran widget
/// below. [QuranPageView] and [QuranSurahListView] set it from their
/// `letterHighlights` and `onLetterTap` parameters.
class LetterHighlightTheme extends InheritedWidget {
  /// The letters to highlight.
  final List<LetterHighlight> highlights;

  /// Called when a letter is tapped.
  final LetterTapCallback? onLetterTap;

  /// Creates a [LetterHighlightTheme].
  const LetterHighlightTheme({
    super.key,
    this.highlights = const [],
    this.onLetterTap,
    required super.child,
  });

  /// The nearest theme, or null.
  static LetterHighlightTheme? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LetterHighlightTheme>();

  @override
  bool updateShouldNotify(LetterHighlightTheme old) =>
      old.onLetterTap != onLetterTap ||
      old.highlights.length != highlights.length ||
      !_same(old.highlights, highlights);

  static bool _same(List<LetterHighlight> a, List<LetterHighlight> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
