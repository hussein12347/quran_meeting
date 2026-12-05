import 'dart:math' as math;
import 'dart:ui';

import '../engine/ink_layout.dart';
import 'ink_view.dart';

/// Gives an opaque highlight colour a soft tint; a colour that already has
/// transparency is used as it is.
Color softHighlight(Color color, double alpha) =>
    color.a >= 0.999 ? color.withValues(alpha: alpha) : color;

/// Builds the highlight bands of a layout in the "natural" style: an ayah is
/// one continuous flat band per printed line, and a highlighted word is a
/// gap-free cell split at the midpoint between neighbouring words (and
/// cut at the edge of an ayah-number ornament, which it never covers). A word cell
/// replaces the ayah band behind it (no darker overlap).
///
/// [ayahColor] and [wordColor] return `null` when nothing is highlighted;
/// [wordColor] gets the 0-based word index inside the ayah.
List<InkBand> buildHighlightBands(
  InkLayout layout, {
  required Color? Function(int surah, int ayah) ayahColor,
  required Color? Function(int surah, int ayah, int wordIndex) wordColor,
  required bool isDark,
}) {
  final ayahAlpha = isDark ? 0.14 : 0.09;
  final wordAlpha = isDark ? 0.20 : 0.18;

  // Group the words into rows by their vertical centre.
  final words = [...layout.words]..sort(
      (a, b) => (a.box.top + a.box.bottom).compareTo(b.box.top + b.box.bottom),
    );
  final rows = <List<InkWord>>[];
  double? rowCentre;
  for (final w in words) {
    final c = (w.box.top + w.box.bottom) / 2;
    if (rowCentre == null || c - rowCentre > InkMetrics.standardPitch / 2) {
      rows.add([]);
    }
    rows.last.add(w);
    rowCentre = c;
  }

  final bands = <InkBand>[];
  for (final row in rows) {
    // Right to left.
    row.sort((a, b) => b.box.right.compareTo(a.box.right));
    var top = double.infinity;
    var bottom = double.negativeInfinity;
    for (final w in row) {
      top = math.min(top, w.box.top);
      bottom = math.max(bottom, w.box.bottom);
    }

    // Word cells, gap-free.
    final cells = <int, (double, double, Color)>{};
    for (var i = 0; i < row.length; i++) {
      final w = row[i].word;
      final c = wordColor(w.surah, w.ayah, w.word - 1);
      if (c == null) continue;
      final b = row[i].box;
      final right = i == 0 ? b.right : (row[i - 1].box.left + b.right) / 2;
      final left =
          i == row.length - 1 ? b.left : (b.left + row[i + 1].box.right) / 2;
      var lo = math.min(left, right);
      var hi = math.max(left, right);
      // A word cell never covers an ayah-number ornament: stop at its edge.
      final centre = (b.left + b.right) / 2;
      for (final m in layout.markers) {
        final mb = m.box;
        if (mb.bottom < top || mb.top > bottom) continue;
        if (mb.right <= lo || mb.left >= hi) continue;
        if ((mb.left + mb.right) / 2 < centre) {
          lo = math.max(lo, mb.right);
        } else {
          hi = math.min(hi, mb.left);
        }
      }
      if (hi - lo < 0.5) {
        lo = b.left;
        hi = b.right;
      }
      cells[i] = (lo, hi, softHighlight(c, wordAlpha));
    }

    // Ayah bands: the span of the ayah on this row, minus the word cells.
    final spans = <String, (int, int, double, double)>{};
    for (var i = 0; i < row.length; i++) {
      final w = row[i].word;
      final key = '${w.surah}:${w.ayah}';
      final b = row[i].box;
      final s = spans[key];
      spans[key] = s == null
          ? (w.surah, w.ayah, b.left, b.right)
          : (w.surah, w.ayah, math.min(s.$3, b.left), math.max(s.$4, b.right));
    }
    for (final m in layout.markers) {
      final b = m.box;
      if (b.bottom < top || b.top > bottom) continue;
      final key = '${m.surah}:${m.ayah}';
      final s = spans[key];
      if (s != null) {
        spans[key] = (
          s.$1,
          s.$2,
          math.min(s.$3, b.left),
          math.max(s.$4, b.right),
        );
      }
    }
    for (final s in spans.values) {
      final c = ayahColor(s.$1, s.$2);
      if (c == null) continue;
      final color = softHighlight(c, ayahAlpha);
      var segments = <(double, double)>[(s.$3, s.$4)];
      for (final cell in cells.entries) {
        final w = row[cell.key].word;
        if (w.surah != s.$1 || w.ayah != s.$2) continue;
        final cut = cell.value;
        final next = <(double, double)>[];
        for (final seg in segments) {
          if (cut.$2 <= seg.$1 || cut.$1 >= seg.$2) {
            next.add(seg);
            continue;
          }
          if (cut.$1 > seg.$1) next.add((seg.$1, cut.$1));
          if (cut.$2 < seg.$2) next.add((cut.$2, seg.$2));
        }
        segments = next;
      }
      for (final seg in segments) {
        if (seg.$2 - seg.$1 < 0.5) continue;
        bands.add(InkBand(Rect.fromLTRB(seg.$1, top, seg.$2, bottom), color));
      }
    }
    for (final cell in cells.values) {
      bands.add(InkBand(Rect.fromLTRB(cell.$1, top, cell.$2, bottom), cell.$3));
    }
  }
  return bands;
}
