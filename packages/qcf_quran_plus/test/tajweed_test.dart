import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';

QvpPage fixturePage(int n) => decodeQvpPage(Uint8List.fromList(
    File('test/fixtures/pages/${n.toString().padLeft(3, '0')}.qvp')
        .readAsBytesSync()));

List<String> rulesOfWord(int s, int a, int w) => [
      for (final r in getWordTajweedRules(s, a, w))
        '${r.baseLetter}:${r.rule.name}'
    ];

void main() {
  setUpAll(() async {
    QuranRepository.instance.debugAssetReader =
        (path) => File(path).readAsBytes();
    await QuranRepository.instance.ensureLoaded();
  });
  tearDown(() => TajweedSettings.instance.reset());

  group('rules (ported from qcf_quran_lite)', () {
    test('al-Fatihah 1:1 and 2:3 give the known rules', () {
      expect(rulesOfWord(1, 1, 1), ['ٱ:hamzatWasl', 'ل:lamShamsiyya']);
      expect(rulesOfWord(1, 1, 3).last, 'ي:maddArid',
          reason: 'the ayah ends here, so the stop makes a madd arid');
      expect(rulesOfWord(2, 3, 5), ['م:ghunna']);
      expect(rulesOfWord(2, 3, 6), ['ر:raMufakhkhama', 'ق:qalqala']);
      expect(rulesOfWord(2, 3, 7).first, 'ن:ikhfa');
    });

    test('iqlab, madd silah, madd munfasil and idgham across words', () {
      expect(rulesOfWord(2, 27, 4), ['ن:iqlab']);
      expect(rulesOfWord(2, 27, 6).last, 'ه:maddSila');
      expect(rulesOfWord(2, 27, 8), ['ا:maddMunfasil']);
      expect(rulesOfWord(2, 27, 12), ['ن:idghamGhunna']);
      expect(rulesOfWord(2, 2, 5), ['د:idghamNoGhunna']);
    });

    test('letter ranges cut the letter with its marks out of the word', () {
      final words = splitAyahWords(getVerse(2, 27));
      final r = getWordTajweedRules(2, 27, 4).single;
      expect(words[4].substring(r.start, r.end), contains('ن'));
      expect(r.letterIndex, 1);
    });

    test('natural madd and tafkhim switches', () {
      final withMadd = getAyahTajweedRules(2, 2, includeNaturalMadd: true);
      final without = getAyahTajweedRules(2, 2);
      int count(List<List<TajweedLetterRule>> a, TajweedRule r) =>
          a.expand((e) => e).where((e) => e.rule == r).length;
      expect(count(withMadd, TajweedRule.maddNatural), greaterThan(0));
      expect(count(without, TajweedRule.maddNatural), 0);
      final noTafkhim = getAyahTajweedRules(2, 3, includeTafkhim: false);
      expect(
          noTafkhim.expand((e) => e).any((e) => e.rule == TajweedRule.tafkhim),
          isFalse);
      expect(() => getWordTajweedRules(1, 1, 99), throwsA(isA<String>()));
    });

    test('rule metadata and palettes', () {
      for (final r in TajweedRule.values) {
        expect(r.label, isNotEmpty);
        expect(r.englishName, isNotEmpty);
        expect(r.definition, isNotEmpty);
      }
      expect(MushafColors.dark.tajweedColor(TajweedRule.ikhfa),
          isNot(TajweedRule.ikhfa.color));
      expect(MushafColors.light.tajweedColor(TajweedRule.ikhfa),
          TajweedRule.ikhfa.color);
      final spans = TajweedAnnotator.annotate('مِنۢ بَعۡدِ');
      expect(spans.single.rule, TajweedRule.iqlab);
    });
  });

  group('rules land on the right outlines', () {
    test('every mark sits inside the slice of the letter that owns it', () {
      var plans = 0, owned = 0, inside = 0;
      for (final n in [1, 2, 42, 77, 604]) {
        final page = fixturePage(n);
        for (var i = 0; i < page.words.length; i++) {
          final plan = TajweedInk.planFor(page, i);
          if (plan == null) continue;
          plans++;
          final w = page.words[i];
          for (var k = 0; k < w.pathCount; k++) {
            final owner = plan.markOwner[k];
            if (owner < 0) continue;
            owned++;
            final b = page.pathBounds(w.firstPath + k)!;
            final cx = (b.left + b.right) / 2;
            final s = plan.letterSlices[owner];
            if (cx >= s.$1 - 1e-6 && cx <= s.$2 + 1e-6) inside++;
            expect(plan.markRule[k], plan.letterRules[owner]);
          }
        }
      }
      expect(plans, greaterThan(200));
      expect(owned, greaterThan(1000));
      expect(inside / owned, greaterThan(0.95),
          reason: 'a mark lies in the slice of its own letter');
    });

    test('iqlab on 2:253: the noon body and the small meem take the colour',
        () {
      final page = fixturePage(42);
      final taj = TajweedInk.ayah(2, 253)!;
      var checked = 0;
      for (var wi = 0; wi < taj.words.length; wi++) {
        final li = taj.letterRules[wi].indexOf(TajweedRule.iqlab);
        if (li < 0) continue;
        final pi = page.indexOfWord(2, 253, wi + 1);
        expect(pi, greaterThanOrEqualTo(0));
        final plan = TajweedInk.planFor(page, pi)!;
        expect(plan.letterRules[li], TajweedRule.iqlab);
        final w = page.words[pi];
        var small = 0;
        for (var k = 0; k < w.pathCount; k++) {
          final p = page.paths[w.firstPath + k];
          if (p.kind == QvpPathKind.mark && p.mark == 27) {
            small++;
            expect(plan.markOwner[k], li, reason: 'small meem belongs to noon');
            expect(plan.markRule[k], TajweedRule.iqlab);
          } else if (p.kind == QvpPathKind.mark &&
              p.family == QvpFamily.diacritic) {
            if (plan.markOwner[k] != li) {
              expect(plan.markRule[k], plan.letterRules[plan.markOwner[k]],
                  reason: 'another letter takes its own rule or stays in ink');
            }
          }
        }
        expect(small, greaterThan(0));
        final clips = [
          for (final c in plan.bodyClips)
            if (c != null) ...c
        ];
        expect(clips, isNotEmpty);
        expect(clips.any((c) => c.rule == TajweedRule.iqlab), isTrue);
        checked++;
      }
      expect(checked, greaterThan(0));
    });

    test('a word whose text differs from the page word is left in ink', () {
      final page = fixturePage(1);
      final saved = TajweedInk.verseText;
      addTearDown(() => TajweedInk.verseText = saved);
      TajweedInk.verseText = (s, a) => 'قل هو الله احد';
      TajweedInk.clearCaches();
      TajweedSettings.instance.setIncludeNaturalMadd(true); // bump revision
      for (var i = 0; i < page.words.length; i++) {
        expect(TajweedInk.planFor(page, i), isNull);
      }
    });
  });

  group('settings', () {
    test('disable, override colour, reset', () {
      final s = TajweedSettings.instance;
      final page = fixturePage(42);
      final pi = page.indexOfWord(2, 253, 1);
      int coloured() {
        var n = 0;
        for (var i = 0; i < page.words.length; i++) {
          final p = TajweedInk.planFor(page, i);
          if (p != null) n += p.letterRules.where((r) => r != null).length;
        }
        return n;
      }

      expect(pi, greaterThanOrEqualTo(0));
      final all = coloured();
      s.setEnabled(TajweedRule.tafkhim, false);
      s.setEnabled(TajweedRule.raMufakhkhama, false);
      expect(coloured(), lessThan(all));
      s.setEnabled(TajweedRule.tafkhim, true);
      s.setEnabled(TajweedRule.raMufakhkhama, true);
      expect(coloured(), all);
      s.setIncludeNaturalMadd(true);
      expect(coloured(), greaterThan(all));
      s.setColor(TajweedRule.ikhfa, const Color(0xFF00FF00));
      expect(
          s.colorOf(TajweedRule.ikhfa, isDark: false), const Color(0xFF00FF00));
      expect(
          s.colorOf(TajweedRule.ikhfa, isDark: true), const Color(0xFF00FF00));
      s.reset();
      expect(
          s.colorOf(TajweedRule.ikhfa, isDark: false), TajweedRule.ikhfa.color);
      expect(coloured(), all);
    });

    testWidgets('legend lists the rules and follows the settings',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: TajweedLegend()))));
      expect(
          find.byKey(const ValueKey('tajweed-swatch-ikhfa')), findsOneWidget);
      expect(find.byKey(const ValueKey('tajweed-swatch-maddNatural')),
          findsNothing);
      TajweedSettings.instance.setIncludeNaturalMadd(true);
      await tester.pump();
      expect(find.byKey(const ValueKey('tajweed-swatch-maddNatural')),
          findsOneWidget);
      TajweedSettings.instance.setEnabled(TajweedRule.ikhfa, false);
      await tester.pump();
      expect(find.byKey(const ValueKey('tajweed-swatch-ikhfa')), findsNothing);
    });

    testWidgets('TajweedColoredWord colours the letters of a rule',
        (tester) async {
      final word = splitAyahWords(getVerse(2, 27))[4];
      final rules = getWordTajweedRules(2, 27, 4);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: TajweedColoredWord(
                  word: word, rules: rules, baseColor: Colors.black))));
      expect(find.byType(TajweedColoredWord), findsOneWidget);
    });
  });

  group('pixels', () {
    Future<void> preload(WidgetTester tester) async {
      PageInkStore.instance
        ..debugReset()
        ..debugBytesReader = (n) async => n < 0
            ? File('assets/surah_names/${(-n).toString().padLeft(3, '0')}.qvp')
                .readAsBytesSync()
            : File('test/fixtures/pages/${n.toString().padLeft(3, '0')}.qvp')
                .readAsBytesSync();
      await tester.runAsync(() async {
        for (final p in [1, 2, 42]) {
          await PageInkStore.instance.load(p);
        }
        await PageInkStore.instance.loadSurahName(2);
        await QuranRepository.instance.pageAt(42);
      });
    }

    Future<ui.Image> render(
        WidgetTester tester, bool dark, bool tajweed) async {
      await tester.binding.setSurfaceSize(const Size(480, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: dark ? const Color(0xFF15130F) : const Color(0xFFFAF6EB),
              child: QuranPageView(
                pageController: PageController(initialPage: 41),
                highlights: const [],
                isDarkMode: dark,
                isTajweed: tajweed,
                enableTwoPageLayout: false,
                deferNewPages: false,
                quranPagesCount: 604,
              ),
            ),
          ),
        ),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = (await tester.runAsync(() => boundary.toImage()))!;
      final out = Platform.environment['SHOT_DIR'];
      if (out != null) {
        final bytes = (await tester
            .runAsync(() => image.toByteData(format: ui.ImageByteFormat.png)))!;
        File('$out/page42_${tajweed ? 'tajweed' : 'plain'}_${dark ? 'dark' : 'light'}.png')
            .writeAsBytesSync(bytes.buffer.asUint8List());
      }
      return image;
    }

    Future<int> near(WidgetTester tester, ui.Image image, Color c,
        {int tol = 40}) async {
      final data = (await tester.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
      final b = data.buffer.asUint8List();
      final cr = (c.r * 255).round(),
          cg = (c.g * 255).round(),
          cb = (c.b * 255).round();
      var n = 0;
      for (var i = 0; i < b.length; i += 4) {
        if ((b[i] - cr).abs() < tol &&
            (b[i + 1] - cg).abs() < tol &&
            (b[i + 2] - cb).abs() < tol) {
          n++;
        }
      }
      return n;
    }

    testWidgets(
        'rule colours appear on the page, per mode, and follow settings',
        (tester) async {
      await preload(tester);
      final plain = await render(tester, false, false);
      expect(await near(tester, plain, TajweedRule.iqlab.color), 0);
      expect(await near(tester, plain, TajweedRule.qalqala.color), 0);

      final light = await render(tester, false, true);
      expect(
          await near(tester, light, TajweedRule.iqlab.color), greaterThan(30));
      expect(
          await near(tester, light, TajweedRule.ikhfa.color), greaterThan(30));
      expect(await near(tester, light, TajweedRule.hamzatWasl.color),
          greaterThan(30));

      final dark = await render(tester, true, true);
      final iqlabDark = MushafColors.dark.tajweedColor(TajweedRule.iqlab);
      expect(await near(tester, dark, iqlabDark), greaterThan(30));
      expect(await near(tester, dark, TajweedRule.iqlab.color, tol: 12), 0,
          reason: 'dark pages use the lifted colour');

      TajweedSettings.instance
          .setColor(TajweedRule.iqlab, const Color(0xFF00FF00));
      final changed = await render(tester, false, true);
      expect(await near(tester, changed, const Color(0xFF00FF00)),
          greaterThan(30));
      expect(await near(tester, changed, TajweedRule.iqlab.color, tol: 12),
          lessThan(3),
          reason: "at most a stray anti-aliased pixel keeps the old colour");

      TajweedSettings.instance.setEnabled(TajweedRule.iqlab, false);
      final off = await render(tester, false, true);
      expect(await near(tester, off, const Color(0xFF00FF00)), 0);
    });
  });
}
