import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';

void main() {
  test('LetterHighlight compares by value', () {
    const a = LetterHighlight(
        surah: 1, ayah: 2, wordIndex: 0, letterIndex: 1, color: Colors.red);
    const b = LetterHighlight(
        surah: 1, ayah: 2, wordIndex: 0, letterIndex: 1, color: Colors.red);
    const c = LetterHighlight(
        surah: 1, ayah: 2, wordIndex: 0, letterIndex: 2, color: Colors.red);
    expect(a, b);
    expect(a == c, isFalse);
    expect(a.part, LetterPart.all);
  });

  test('theme notifies when highlights change', () {
    const x = LetterHighlightTheme(child: SizedBox());
    const y = LetterHighlightTheme(highlights: [
      LetterHighlight(surah: 1, ayah: 1, wordIndex: 0, letterIndex: 0)
    ], child: SizedBox());
    expect(y.updateShouldNotify(x), isTrue);
    expect(x.updateShouldNotify(x), isFalse);
  });
}
