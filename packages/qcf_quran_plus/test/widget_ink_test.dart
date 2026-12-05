import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';

Uint8List fixture(int page) => page < 0
    ? File('assets/surah_names/${(-page).toString().padLeft(3, '0')}.qvp')
        .readAsBytesSync()
    : File('test/fixtures/pages/${page.toString().padLeft(3, '0')}.qvp')
        .readAsBytesSync();

/// Counts pixels of [image] matching [test].
Future<int> countPixels(WidgetTester tester, ui.Image image,
    bool Function(int r, int g, int b) test) async {
  final data = await tester
      .runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba));
  final bytes = data!.buffer.asUint8List();
  var n = 0;
  for (var i = 0; i < bytes.length; i += 4) {
    if (test(bytes[i], bytes[i + 1], bytes[i + 2])) n++;
  }
  return n;
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<ui.Image> capture(WidgetTester tester, GlobalKey key,
    {String? savePath}) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = (await tester.runAsync(() => boundary.toImage(pixelRatio: 2)))!;
  if (savePath != null) {
    final bytes = (await tester
        .runAsync(() => image.toByteData(format: ui.ImageByteFormat.png)))!;
    File(savePath).writeAsBytesSync(bytes.buffer.asUint8List());
  }
  return image;
}

void main() {
  setUpAll(() async {
    QuranRepository.instance.debugAssetReader =
        (path) => File(path).readAsBytes();
    await QuranRepository.instance.ensureLoaded();
  });

  setUp(() {
    PageInkStore.instance
      ..debugReset()
      ..debugBytesReader = (n) async => fixture(n);
  });

  tearDown(() => PageInkStore.instance.debugReset());

  Future<void> preload(WidgetTester tester, List<int> pages) async {
    await tester.runAsync(() async {
      for (final p in pages) {
        await PageInkStore.instance.load(p);
      }
      await PageInkStore.instance.loadSurahName(2);
      await QuranRepository.instance.pageAt(2);
    });
  }

  Widget pageApp({
    required bool tajweed,
    required bool dark,
    required GlobalKey key,
    void Function(int, int, int, String)? onWordTap,
    void Function(int, int)? onVerseTap,
    PageController? controller,
  }) {
    return MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      home: Scaffold(
        body: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: dark ? Colors.black : Colors.white,
            child: QuranPageView(
              pageController: controller ?? PageController(initialPage: 1),
              highlights: const [],
              isDarkMode: dark,
              isTajweed: tajweed,
              enableTwoPageLayout: false,
              deferNewPages: false,
              onWordTap: onWordTap,
              onVerseTap: onVerseTap,
              quranPagesCount: 604,
            ),
          ),
        ),
      ),
    );
  }

  bool isBlue(int r, int g, int b) => b > 150 && r < 90 && g < 140;
  bool isInk(int r, int g, int b) => r < 60 && g < 60 && b < 60;
  bool isLightInk(int r, int g, int b) => r > 200 && g > 200 && b > 200;

  testWidgets('QuranPageView draws page 2 from vector ink (normal mode)',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await preload(tester, [1, 2]);
    final key = GlobalKey();
    await tester.pumpWidget(pageApp(tajweed: false, dark: false, key: key));
    await settle(tester);
    expect(find.byType(QuranLine), findsWidgets);
    expect(find.byType(SurahHeaderWidget), findsOneWidget);
    final image = await capture(tester, key,
        savePath: Platform.environment['SHOT_DIR'] == null
            ? null
            : '${Platform.environment['SHOT_DIR']}/page2_normal.png');
    expect(await countPixels(tester, image, isInk), greaterThan(8000));
    expect(await countPixels(tester, image, isBlue), 0,
        reason: 'normal mode has no tajweed colours');
  });

  testWidgets('tajweed mode colours letters by rule', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await preload(tester, [1, 2]);
    final key = GlobalKey();
    await tester.pumpWidget(pageApp(tajweed: true, dark: false, key: key));
    await settle(tester);
    final image = await capture(tester, key,
        savePath: Platform.environment['SHOT_DIR'] == null
            ? null
            : '${Platform.environment['SHOT_DIR']}/page2_tajweed.png');
    // 2:2-5 carry rules (madd, ghunna, ikhfa...): some pixels are not ink.
    expect(
        await countPixels(
            tester, image, (r, g, b) => (r - g).abs() + (g - b).abs() > 90),
        greaterThan(200));
    expect(await countPixels(tester, image, isInk), greaterThan(8000));
  });

  testWidgets('dark mode draws light ink on dark', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await preload(tester, [1, 2]);
    final key = GlobalKey();
    await tester.pumpWidget(pageApp(tajweed: false, dark: true, key: key));
    await settle(tester);
    final image = await capture(tester, key,
        savePath: Platform.environment['SHOT_DIR'] == null
            ? null
            : '${Platform.environment['SHOT_DIR']}/page2_dark.png');
    expect(await countPixels(tester, image, isLightInk), greaterThan(5000));
  });

  testWidgets('a tap on a word reports surah, ayah, word index and text',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await preload(tester, [1, 2]);
    final taps = <List<Object>>[];
    final verses = <List<int>>[];
    await tester.pumpWidget(pageApp(
      tajweed: false,
      dark: false,
      key: GlobalKey(),
      onWordTap: (s, a, w, t) => taps.add([s, a, w, t]),
      onVerseTap: (s, a) => verses.add([s, a]),
    ));
    await settle(tester);
    // The first text line of page 2 holds the start of 2:1 (the right edge).
    final line = find.byType(QuranLine).first;
    final box = tester.getRect(line);
    await tester.tapAt(Offset(box.right - 20, box.center.dy));
    await tester.pump();
    expect(taps, isNotEmpty);
    expect(taps.first[0], 2);
    expect(taps.first[1], 1);
    expect(taps.first[2], 0);
    expect((taps.first[3] as String).isNotEmpty, isTrue);
    expect(verses.first, [2, 1]);
  });

  testWidgets('word and verse highlights paint behind the ink', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await preload(tester, [1, 2]);
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: Colors.white,
            child: QuranPageView(
              pageController: PageController(initialPage: 1),
              highlights: [
                HighlightVerse(
                    surah: 2, verseNumber: 3, page: 2, color: Colors.red),
              ],
              wordHighlights: [
                WordHighlight(
                    surah: 2,
                    verseNumber: 2,
                    wordIndex: 0,
                    backgroundColor: Colors.green,
                    textColor: Colors.yellow),
              ],
              isDarkMode: false,
              enableTwoPageLayout: false,
              deferNewPages: false,
            ),
          ),
        ),
      ),
    ));
    await settle(tester);
    final image = await capture(tester, key,
        savePath: Platform.environment['SHOT_DIR'] == null
            ? null
            : '${Platform.environment['SHOT_DIR']}/page2_highlight.png');
    expect(
        await countPixels(
            tester, image, (r, g, b) => r > 200 && g < 150 && b < 150),
        greaterThan(200),
        reason: 'verse band');
    expect(
        await countPixels(
            tester, image, (r, g, b) => g > 100 && r < 60 && b < 60),
        greaterThan(300),
        reason: 'word background');
  });

  testWidgets('QuranSurahListView reflows ayahs from the vector ink',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await preload(tester, [1, 2]);
    await tester.runAsync(() => PageInkStore.instance.loadSurahName(1));
    final key = GlobalKey();
    final taps = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: Colors.white,
            child: QuranSurahListView(
              surahNumber: 1,
              highlights: const [],
              onWordTap: (s, a, w, t) => taps.add(w),
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(AyahInkText), findsWidgets);
    final image = await capture(tester, key,
        savePath: Platform.environment['SHOT_DIR'] == null
            ? null
            : '${Platform.environment['SHOT_DIR']}/surah1_list.png');
    expect(await countPixels(tester, image, isInk), greaterThan(5000));
  });

  testWidgets('custom header and basmallah builders still apply',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await preload(tester, [1, 2]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: QuranPageView(
          pageController: PageController(initialPage: 1),
          highlights: const [],
          isDarkMode: false,
          enableTwoPageLayout: false,
          deferNewPages: false,
          surahHeaderBuilder: (c, s) => Text('HEADER $s'),
          basmallahBuilder: (c, s) => Text('BASMALLAH $s'),
        ),
      ),
    ));
    await settle(tester);
    expect(find.text('HEADER 2'), findsOneWidget);
    expect(find.text('BASMALLAH 2'), findsOneWidget);
  });
}
