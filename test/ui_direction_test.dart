import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/core/app_state.dart';
import 'package:the_great_quran/main.dart';
import 'package:the_great_quran/ui/design/ui_style.dart';
import 'package:the_great_quran/ui/widgets/mic_bar.dart';

void setLanguage(AppLanguage lang) {
  AppState.instance.setLanguage(lang);
}

Widget host(Widget child) => MaterialApp(
      home: Directionality(
        textDirection: AppState.instance.lang.isRtl
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: Scaffold(body: Center(child: child)),
      ),
    );

Widget dock({bool recording = false, bool maglis = false}) =>
    BottomActionBar(
      isRecording: recording,
      c: AppState.instance.colors,
      onMic: () {},
      isBlur: true,
      onToggleBlur: () {},
      isTajweed: true,
      onToggleTajweed: () {},
      surahName: AppState.instance.lang.isRtl ? 'المنافقون' : 'Al-Munafiqun',
      onSurahTap: () {},
      isInMaglis: maglis,
      maglisPeerCount: 4,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('app root follows the language', (tester) async {
    // Reads the root MaterialApp without booting the native Quran engine.
    for (final (lang, direction) in [
      (AppLanguage.ar, TextDirection.rtl),
      (AppLanguage.en, TextDirection.ltr),
    ]) {
      setLanguage(lang);
      late MaterialApp root;
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            final shell = const QuranApp().build(context) as ListenableBuilder;
            expect(
              shell.listenable,
              same(AppState.instance.themeAndLanguageListenable),
            );
            root = shell.builder(context, null) as MaterialApp;
            return const SizedBox();
          },
        ),
      );
      final probe = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          locale: root.locale,
          supportedLocales: root.supportedLocales,
          localizationsDelegates: root.localizationsDelegates,
          home: SizedBox(key: probe),
        ),
      );
      expect(Directionality.of(probe.currentContext!), direction);
    }
  });

  testWidgets('disclosure chevron relies on Material mirroring', (
    tester,
  ) async {
    for (final lang in AppLanguage.values) {
      setLanguage(lang);
      await tester.pumpWidget(host(UiChevron(key: UniqueKey())));
      final icon = tester.widget<Icon>(find.byType(Icon)).icon!;
      expect(icon, Icons.chevron_right_rounded, reason: '$lang');
      expect(icon.matchTextDirection, isTrue);
    }
  });

  testWidgets('dock keeps its places in both languages', (tester) async {
    for (final lang in AppLanguage.values) {
      setLanguage(lang);
      await tester.pumpWidget(host(dock(maglis: true)));
      await tester.pumpAndSettle();
      double x(IconData icon) => tester.getCenter(find.byIcon(icon)).dx;
      expect(
        x(Icons.call_end_rounded),
        lessThan(x(Icons.record_voice_over_rounded)),
      );
      expect(
        x(Icons.record_voice_over_rounded),
        lessThan(x(Icons.mic_rounded)),
      );
    }
  });

  testWidgets('dock never overflows, in any mode, width or transition', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final double width in [280, 320, 360, 412, 900]) {
      tester.view.physicalSize = Size(width, 700);
      for (final lang in AppLanguage.values) {
        setLanguage(lang);
        for (final bar in [
          dock(),
          dock(recording: true),
          dock(maglis: true),
          dock(maglis: true, recording: true),
        ]) {
          await tester.pumpWidget(host(bar));
          for (int i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 40));
            expect(tester.takeException(), isNull, reason: '$width $lang');
          }
        }
      }
    }
  });
}
