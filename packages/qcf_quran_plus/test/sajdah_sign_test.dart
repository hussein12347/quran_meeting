// The sajdah sign (the overline above a prostration verse and its ۩) is
// placed with its line, at its printed offsets.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcf_quran_plus/src/engine/ink_layout.dart';
import 'package:qcf_quran_plus/src/engine/qvp_page.dart';
import 'package:qcf_quran_plus/src/services/page_ink_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('page 176 line 15 carries the sajdah of 7:206', () async {
    final store = PageInkStore.instance
      ..debugReset()
      ..debugBytesReader = ((n) async =>
          File('test/fixtures/pages/${n.toString().padLeft(3, '0')}.qvp')
              .readAsBytes());
    final ink = await store.load(176);
    var sajdahs = 0;
    var di = -1;
    for (var i = 0; i < ink.page.decorations.length; i++) {
      if (ink.page.decorations[i].kind == QvpDecorationKind.sajdah) {
        sajdahs++;
        di = i;
      }
    }
    expect(sajdahs, 1);
    final d = ink.page.decorations[di];
    expect(d.surah, 7);
    expect(d.ayah, 206);
    final layout = layoutPrintedLine(ink, d.line);
    final placed =
        layout.sajdahs.where((m) => m.decorationIndex == di).toList();
    expect(placed, hasLength(1));
    // Anchored like the words of its line, so the overline sits above them.
    expect(placed.single.dy, closeTo(layout.words.first.dy, 1e-9));
  });
}
