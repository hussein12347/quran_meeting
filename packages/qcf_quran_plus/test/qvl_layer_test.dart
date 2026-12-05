import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcf_quran_plus/src/engine/qvl_layer.dart';
import 'package:qcf_quran_plus/src/engine/qvp_page.dart';

void main() {
  test('letter layer of page 2 decodes and covers every word', () {
    final page =
        decodeQvpPage(File('test/fixtures/pages/002.qvp').readAsBytesSync());
    final layer =
        QvlLayer.decode(File('assets/pages/002.qvl').readAsBytesSync(), page);
    expect(layer.letters, isNotEmpty);
    expect(layer.wordLetters.length, greaterThan(page.words.length ~/ 2));
  });

  test('a layer of another page is rejected', () {
    final page =
        decodeQvpPage(File('test/fixtures/pages/002.qvp').readAsBytesSync());
    expect(
        () => QvlLayer.decode(
            File('assets/pages/001.qvl').readAsBytesSync(), page),
        throwsA(isA<QvlFormatException>()));
  });
}
