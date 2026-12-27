import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/core/app_state.dart';
import 'package:the_great_quran/core/highlighting_controller.dart';
import 'package:the_great_quran/l10n/l10n.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/ui/design/app_theme.dart';
import 'package:the_great_quran/ui/feature_hints.dart';
import 'package:the_great_quran/ui/widgets/quran_words.dart';
import 'package:the_great_quran/ui/zoom/zoom_home_screen.dart';
import 'package:the_great_quran/ui/zoom/zoom_session_screen.dart';

import 'fakes.dart';

final AppState app = AppState.instance;
final FeatureHints hints = FeatureHints.instance;
final MaglisController maglis = MaglisController.instance;
final GlobalKey shotKey = GlobalKey();

/// Set SHOTS to a folder to look at the screens as well.
final String? shots = Platform.environment['SHOTS'];

Future<void> shoot(WidgetTester tester, String name) async {
  if (shots == null) return;
  await tester.runAsync(() async {
    final boundary =
        shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> settle(WidgetTester tester, [int tenths = 12]) async {
  for (int i = 0; i < tenths; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget host(Widget home) => RepaintBoundary(
  key: shotKey,
  child: MaterialApp(
    key: UniqueKey(),
    debugShowCheckedModeBanner: false,
    theme: AppThemeBuilder.themeFor(app.theme, app.colors, app.isDarkMode),
    home: Directionality(textDirection: app.lang.direction, child: home),
  ),
);

Widget home() => host(
  ZoomHomeScreen(onOpenMushaf: () {}, onOpenActiveSession: () {}),
);

FeatureHint? shownHint(WidgetTester tester) =>
    tester.widgetList<InlineHint>(find.byType(InlineHint)).firstOrNull?.hint;

/// What wears the gold ring, by the hints it is about.
FeatureHint? ringed(WidgetTester tester) {
  final glow = find.ancestor(
    of: find.byWidgetPredicate((w) => '${w.runtimeType}' == '_PulseRing'),
    matching: find.byType(HintGlow),
  );
  return tester.widgetList<HintGlow>(glow).firstOrNull?.hints.first;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await QuranWords.ensureWordsLoaded();
    Future<ByteData> file(String name) async =>
        ByteData.sublistView(File('assets/fonts/$name').readAsBytesSync());
    for (final (family, data) in [
      ('onest', file('Onest-Variable.ttf')),
      ('vazirmatn', file('Vazirmatn-Variable.ttf')),
      ('MaterialIcons', rootBundle.load('fonts/MaterialIcons-Regular.otf')),
    ]) {
      await (FontLoader(family)..addFont(data)).load();
    }
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await hints.reset();
    app.setLanguage(AppLanguage.en);
  });

  void sized(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  group('in the room', () {
    late FakeNetwork net;
    late HighlightingController words;

    void people(List<String> others) {
      net
        ..remotePeerIds = others
        ..participantCount = others.length + 1;
      maglis.showSessionForTesting(session(net));
    }

    setUp(() {
      net = FakeNetwork();
      words = HighlightingController();
    });
    tearDown(() {
      maglis.showSessionForTesting(null);
      words.dispose();
    });

    Widget room() => host(
      ZoomSessionScreen(onOpenMushaf: () {}, controller: words),
    );

    testWidgets('no coaching hints clutter home or room', (tester) async {
      sized(tester, const Size(390, 844));
      await tester.pumpWidget(home());
      await settle(tester);
      expect(find.byType(InlineHint), findsNothing);
      expect(ringed(tester), isNull);

      people(const ['yusuf']);
      await tester.pumpWidget(room());
      await settle(tester);
      expect(find.byType(InlineHint), findsNothing);
      expect(ringed(tester), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('people without a name, and a meeting without a title', (
      tester,
    ) async {
      sized(tester, const Size(390, 844));
      for (final lang in [AppLanguage.ar, AppLanguage.en]) {
        app.setLanguage(lang);
        people(const ['yusuf']);
        await tester.pumpWidget(room());
        await settle(tester);
        expect(find.text(appL10n.roomYou), findsOneWidget);
        expect(find.text(appL10n.roomGuest), findsOneWidget);
        expect(find.text(appL10n.appName), findsOneWidget);
      }
      // Others must not read "You" as the name of who wrote to them.
      maglis.sendChatMessage('salam');
      expect(maglis.chatMessages.last.senderName, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });

    for (final (size, tag) in const [
      (Size(390, 844), 'phone'),
      (Size(320, 568), 'small'),
      (Size(780, 360), 'wide'),
      (Size(1024, 768), 'tablet'),
    ]) {
      for (final lang in [AppLanguage.ar, AppLanguage.en]) {
        testWidgets('everything fits, $tag ${lang.name}', (tester) async {
          sized(tester, size);
          app.setLanguage(lang);
          await tester.pumpWidget(home());
          await settle(tester);
          expect(tester.takeException(), isNull);
          await shoot(tester, 'home_${tag}_${lang.name}');
          for (final (count, others) in const [
            (1, <String>[]),
            (3, ['yusuf', 'maryam']),
          ]) {
            people(others);
            await tester.pumpWidget(room());
            await settle(tester);
            expect(tester.takeException(), isNull);
            await shoot(tester, 'room${count}_${tag}_${lang.name}');
          }
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  });
}

MaglisActiveSession session(FakeNetwork net) => MaglisActiveSession(
  roomCode: '49882',
  localPeerId: 'me',
  net: net,
  page: 1,
  cursor: (surah: 1, ayah: 1, word: null),
);
