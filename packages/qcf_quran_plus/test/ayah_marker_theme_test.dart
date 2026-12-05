import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';
import 'package:qcf_quran_plus/src/widgets/ink_view.dart';

void main() {
  test('palette takes a custom marker colour, dark falls back to it', () {
    final a = InkPalette.resolve(
        ink: Colors.black,
        isDark: false,
        family: false,
        markerColor: Colors.red);
    expect(a.marker, Colors.red);
    final b = InkPalette.resolve(
        ink: Colors.white,
        isDark: true,
        family: false,
        markerColor: Colors.red);
    expect(b.marker, Colors.red);
    final c = InkPalette.resolve(
        ink: Colors.white,
        isDark: true,
        family: false,
        markerColor: Colors.red,
        markerDarkColor: Colors.blue);
    expect(c.marker, Colors.blue);
    final d =
        InkPalette.resolve(ink: Colors.black, isDark: false, family: false);
    expect(d.marker, const Color(0xFF1E8E6E));
  });

  testWidgets('theme notifies on change', (tester) async {
    const a = AyahMarkerTheme(color: Colors.red, child: SizedBox());
    const b = AyahMarkerTheme(color: Colors.blue, child: SizedBox());
    expect(b.updateShouldNotify(a), isTrue);
    expect(a.updateShouldNotify(a), isFalse);
  });
}
