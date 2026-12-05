// The sajdah sign follows a prostration verse through the passage reflow:
// the ۩ closes the verse after its last word, and the overline stroke is
// repeated on every row its words span, stretched to cover them.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcf_quran_plus/src/engine/ink_layout.dart';
import 'package:qcf_quran_plus/src/services/page_ink_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('collectAyah picks up the sajdah sign of 7:206', () async {
    final store = PageInkStore.instance
      ..debugReset()
      ..debugBytesReader = ((n) async =>
          File('test/fixtures/pages/${n.toString().padLeft(3, '0')}.qvp')
              .readAsBytes());
    final ink = await store.load(176);
    final items = collectAyah(ink, 7, 206);
    expect(items.sajdahs, hasLength(2));
    final sign = items.sajdahs.where((p) => p.words.isEmpty).toList();
    final strokes = items.sajdahs.where((p) => p.words.isNotEmpty).toList();
    expect(sign, hasLength(1));
    expect(strokes, hasLength(1));
    // The overline covers the words printed underneath it.
    expect(strokes.single.words, isNotEmpty);
    for (final wi in strokes.single.words) {
      expect(items.words.map((w) => w.wordIndex), contains(wi));
    }
  });

  test('layoutPassage places the ۩ and repeats the overline over its words',
      () async {
    final store = PageInkStore.instance
      ..debugReset()
      ..debugBytesReader = ((n) async =>
          File('test/fixtures/pages/${n.toString().padLeft(3, '0')}.qvp')
              .readAsBytes());
    final ink = await store.load(176);
    final items = collectAyah(ink, 7, 206);
    // Narrow rows so the verse wraps over several rows.
    final layout = layoutPassage([items], 140);
    final strokePart =
        items.sajdahs.firstWhere((p) => p.words.isNotEmpty);
    final signPart = items.sajdahs.firstWhere((p) => p.words.isEmpty);

    final strokes =
        layout.reflowSigns.where((s) => s.pathIndex == strokePart.pathIndex);
    expect(strokes, isNotEmpty);
    // Every stroke copy covers its words' span on that row.
    for (final s in strokes) {
      final span = s.kx * (strokePart.box.right - strokePart.box.left);
      final covered = layout.words
          .where((w) => strokePart.words.contains(w.wordIndex) &&
              (w.dy - s.dy).abs() < 1e-6)
          .fold<double>(0, (acc, w) => acc + w.box.width);
      expect(span, greaterThanOrEqualTo(covered - 1e-6));
      expect(span, lessThanOrEqualTo(covered + 40));
    }
    // The stroke count is the number of rows the covered words span.
    final rows = layout.words
        .where((w) => strokePart.words.contains(w.wordIndex))
        .map((w) => w.dy)
        .toSet();
    expect(strokes, hasLength(rows.length));

    // The ۩ flows between the last word and the medallion.
    final sign = layout.reflowSigns
        .where((s) => s.pathIndex == signPart.pathIndex)
        .toList();
    expect(sign, hasLength(1));
    final lastWord = layout.words
        .firstWhere((w) => w.wordIndex == items.words.last.wordIndex);
    final marker = layout.markers.single;
    // Same row as the verse's end, reading order: word, ۩, ring (rtl).
    expect(sign.single.dy, closeTo(lastWord.dy, 1e-6));
    expect(sign.single.dx + signPart.box.right,
        lessThanOrEqualTo(lastWord.box.left + 1e-6));
    expect(sign.single.dx + signPart.box.left,
        greaterThanOrEqualTo(marker.box.left - 1e-6));
  });
}
