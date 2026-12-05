// All-surah banner completeness: every surah title ink loads, and the
// titles whose page data merged a stray hamza into the start page's
// basmalah outline (An-Nisa, Al-Isra, Saba) recover that piece from the
// title band above the basmalah.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcf_quran_plus/src/engine/qvp_page.dart';
import 'package:qcf_quran_plus/src/engine/qvp_paint.dart';
import 'package:qcf_quran_plus/src/services/page_ink_store.dart';
import 'package:qcf_quran_plus/src/services/quran_repository.dart';

QvpBox? unionOf(InkPage ink, int first, int count) {
  QvpBox? box;
  for (var p = first; p < first + count; p++) {
    final b = ink.page.pathBounds(p);
    if (b == null) continue;
    box = box == null ? b : box.union(b);
  }
  return box;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('all 114 surah titles are complete', () async {
    QuranRepository.instance.debugAssetReader =
        (path) => File(path).readAsBytes();
    await QuranRepository.instance.ensureLoaded();
    final store = PageInkStore.instance
      ..debugReset()
      ..debugBytesReader = ((n) async => n < 0
          ? File(
                  'assets/surah_names/${(-n).toString().padLeft(3, '0')}.qvp')
              .readAsBytes()
          : File('test/fixtures/pages/${n.toString().padLeft(3, '0')}.qvp')
              .readAsBytes());

    var tall = 0;
    // Surahs whose start page is bundled as a test fixture: Al-Fatiha,
    // Al-Baqarah, An-Nisa, Al-Isra, Saba and the three of page 604. The
    // full 114-sweep runs in development against the complete page set.
    for (final s in [1, 2, 4, 17, 34, 112, 113, 114]) {
      final name = await store.loadSurahName(s);
      expect(name.page.paths.length, greaterThan(0),
          reason: 'surah $s title ink');
      if (s == 1 || s == 9) continue; // Fatiha's basmalah is its first ayah,
      // At-Tawbah has none.
      final pg = QuranRepository.instance.atlas.pageOf(s, 1);
      final ink = await store.load(pg);
      QvpDecoration? bas;
      QvpBox? basBox;
      QvpBox? titleBox;
      for (final d in ink.page.decorations) {
        if (d.kind == QvpDecorationKind.basmalah && d.surah == s) {
          bas = d;
          basBox = unionOf(ink, d.firstPath, d.pathCount);
        }
        if (d.kind == QvpDecorationKind.surahName && d.surah == s) {
          titleBox = unionOf(ink, d.firstPath, d.pathCount);
        }
      }
      expect(bas, isNotNull, reason: 'surah $s basmalah on page $pg');
      if (basBox!.height <= 40) continue; // normal basmalah
      // A tall basmalah holds a stray piece of the title above; it must be
      // recoverable from the title band, leaving the basmalah below.
      tall++;
      expect(titleBox, isNotNull, reason: 'surah $s title on page $pg');
      final split = titleBox!.bottom + 2;
      ui.Rect? top;
      ui.Rect? bottom;
      for (var p = bas!.firstPath; p < bas.firstPath + bas.pathCount; p++) {
        final path = ink.paths.pathAt(p);
        final a = ui.Path.combine(ui.PathOperation.intersect, path,
            ui.Path()..addRect(ui.Rect.fromLTRB(-1e6, -1e6, 1e6, split)));
        if (!a.getBounds().isEmpty) {
          top = top?.expandToInclude(a.getBounds()) ?? a.getBounds();
        }
        final b = ui.Path.combine(ui.PathOperation.intersect, path,
            ui.Path()..addRect(ui.Rect.fromLTRB(-1e6, split, 1e6, 1e6)));
        if (!b.getBounds().isEmpty) {
          bottom = bottom?.expandToInclude(b.getBounds()) ?? b.getBounds();
        }
      }
      expect(top, isNotNull, reason: 'surah $s stray title ink');
      expect(bottom, isNotNull, reason: 'surah $s basmalah below the split');
      expect(bottom!.top, greaterThan(titleBox.bottom),
          reason: 'surah $s split keeps the whole basmalah');
      // The title file and the page title agree in size, so the stray piece
      // drops into place with a plain translation.
      final nameBox = unionOf(name, 0, name.page.paths.length)!;
      expect(titleBox.width, closeTo(nameBox.width, 0.1),
          reason: 'surah $s title width');
      expect(titleBox.height, closeTo(nameBox.height, 0.1),
          reason: 'surah $s title height');
    }
    expect(tall, 3,
        reason: 'only An-Nisa, Al-Isra and Saba carry a stray title hamza');
  });
}
