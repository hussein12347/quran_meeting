import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';

void main() {
  test('warmAround looks ahead in the reading direction and drops old work',
      () async {
    final store = PageInkStore.instance..debugReset();
    final asked = <int>[];
    store.debugBytesReader = (n) async {
      asked.add(n);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return Uint8List.fromList(
          File('test/fixtures/pages/001.qvp').readAsBytesSync());
    };
    store.warmAround(100);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(asked.first, 100);
    expect(asked, containsAll([101, 105, 99, 98]));
    expect(asked, isNot(contains(106)));
    asked.clear();
    // Reading backwards: more pages are loaded below than above.
    store.warmAround(99);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(asked, contains(94));
    expect(asked, isNot(contains(102)));
    // A jump drops what was still queued.
    asked.clear();
    store.warmAround(200);
    store.warmAround(400);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(asked, isNot(contains(205)));
    expect(asked, contains(405));
    store.debugReset();
  });

  test('maxCachedPages is raised', () {
    expect(PageInkStore.maxCachedPages, 32);
  });
}
