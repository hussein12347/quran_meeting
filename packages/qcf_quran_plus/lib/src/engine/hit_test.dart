/// Gap-aware hit testing, ported to pure Dart from
/// [Quran Engine](https://github.com/quran-ws/quran-engine)
/// (`docs/HOW-IT-WORKS.md`, "Which word is under a finger").
///
/// Words on a printed line do not sit in neat boxes: one word's tail often
/// reaches into the next word's space, and the space between two words is
/// not a dead zone. The engine's rule, reproduced here:
///
/// 1. Test the exact ink first: a point inside a word's box names that word.
/// 2. Off the ink, find the line by its band (the horizontal strip the line
///    occupies).
/// 3. Inside the band, a point in the gap between two words names the nearer
///    word, splitting the gap 60/40 towards the *preceding* word, because
///    that is where the trailing ink goes in this print.
///
/// Coordinates are arbitrary units; RTL reading order is expressed by
/// listing each band's words in reading order with their x extents.
library;

/// The horizontal extent of one word on a line.
class WordBox {
  /// The smaller x of the word's extent.
  final double left;

  /// The larger x of the word's extent.
  final double right;

  /// The word's key, e.g. `2:255:3` (surah:ayah:wordIndex).
  final String key;

  /// Creates a [WordBox].
  const WordBox({required this.left, required this.right, required this.key});

  bool _containsX(double x) => x >= left && x <= right;
}

/// The horizontal strip one printed line occupies.
class LineBand {
  /// The top y of the band.
  final double top;

  /// The bottom y of the band.
  final double bottom;

  /// The words of the line, in reading order (right to left on an RTL page).
  final List<WordBox> words;

  /// Creates a [LineBand].
  const LineBand({
    required this.top,
    required this.bottom,
    required this.words,
  });

  bool _containsY(double y) => y >= top && y <= bottom;
}

/// The gap-aware hit test.
abstract final class QuranHitTest {
  /// The share of an inter-word gap awarded to the preceding word.
  static const double precedingGapShare = 0.6;

  /// Returns the key of the word under (`x`, `y`), or `null` when [bands]
  /// is empty.
  ///
  /// Exact-ink hits win over every band rule. When (`x`, `y`) is off the
  /// ink, the vertically nearest band is used and the gap rule resolves the
  /// word, so no point of a line is a dead zone.
  static String? gapAwareHit(List<LineBand> bands, double x, double y) {
    // 1. Exact ink, across every band.
    for (final band in bands) {
      if (!band._containsY(y)) continue;
      for (final word in band.words) {
        if (word._containsX(x)) return word.key;
      }
    }

    // 2. The vertically nearest band.
    LineBand? nearest;
    var nearestDistance = double.infinity;
    for (final band in bands) {
      final distance = y < band.top
          ? band.top - y
          : y > band.bottom
              ? y - band.bottom
              : 0.0;
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = band;
      }
    }
    final band = nearest;
    if (band == null || band.words.isEmpty) return null;

    // 3. Inside the band: the nearest word, splitting each gap 60/40
    // towards the preceding (earlier in reading order) word.
    final words = band.words;
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      if (word._containsX(x)) return word.key;

      // The gap between this word and the next one in reading order. In an
      // RTL line the next word sits at a smaller x.
      if (i + 1 < words.length) {
        final next = words[i + 1];
        final gapRight = word.left; // low x of the preceding word
        final gapLeft = next.right; // high x of the following word
        if (x < gapRight && x > gapLeft) {
          final gapWidth = gapRight - gapLeft;
          final threshold = gapRight - gapWidth * precedingGapShare;
          return x >= threshold ? word.key : next.key;
        }
      }
    }

    // Off the ends of the line: the margin belongs to the outermost word.
    final first = words.first;
    if (x > first.right) return first.key;
    final last = words.last;
    if (x < last.left) return last.key;

    // Overlapping extents that no box claimed exactly: nearest by center.
    var best = words.first;
    var bestDistance = double.infinity;
    for (final word in words) {
      final center = (word.left + word.right) / 2;
      final distance = (x - center).abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        best = word;
      }
    }
    return best.key;
  }
}
