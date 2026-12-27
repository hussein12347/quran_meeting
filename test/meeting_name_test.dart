import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/core/app_state.dart';
import 'package:the_great_quran/l10n/l10n.dart';
import 'package:the_great_quran/maglis/maglis.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/meeting/meeting_store.dart';
import 'package:the_great_quran/ui/design/app_theme.dart';
import 'package:the_great_quran/ui/zoom/zoom_home_screen.dart';
import 'package:the_great_quran/ui/zoom/zoom_prejoin_sheets.dart';
import 'package:the_great_quran/ui/zoom/zoom_session_sheets.dart';

import 'fakes.dart';

/// Everyone gives their name once, before the first meeting.

final AppState app = AppState.instance;
final MaglisController maglis = MaglisController.instance;
final MeetingStore store = MeetingStore.instance;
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

Widget host(Widget child) => RepaintBoundary(
  key: shotKey,
  child: MaterialApp(
    key: UniqueKey(),
    debugShowCheckedModeBanner: false,
    theme: AppThemeBuilder.themeFor(app.theme, app.colors, app.isDarkMode),
    home: Directionality(
      textDirection: app.lang.direction,
      child: Scaffold(body: child),
    ),
  ),
);

/// Opens the page the way the app does, over another one.
Future<void> open(WidgetTester tester, void Function(BuildContext) show) async {
  await tester.pumpWidget(
    host(
      Builder(
        builder: (context) =>
            TextButton(onPressed: () => show(context), child: const Text('go')),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await settle(tester);
}

Future<void> settle(WidgetTester tester) async {
  for (int i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder field(String hint) => find.ancestor(
  of: find.text(hint),
  matching: find.byType(TextField),
);
Finder get nameField => field(appL10n.homeYourName);
Finder get codeField => field(appL10n.homeEnterCode);

bool hasFocus(WidgetTester tester, Finder field) => tester
    .state<EditableTextState>(
      find.descendant(of: field, matching: find.byType(EditableText)),
    )
    .widget
    .focusNode
    .hasFocus;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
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

  void sized(WidgetTester tester, [Size size = const Size(360, 740)]) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  Widget home({String? code}) => host(
    ZoomHomeScreen(
      onOpenMushaf: () {},
      onOpenActiveSession: () {},
      pendingJoinCode: code,
    ),
  );

  // Stays first: only here has the store not been read yet.
  testWidgets('a link that opens the app still finds the saved name', (
    tester,
  ) async {
    sized(tester);
    SharedPreferences.setMockInitialValues({
      'qm_display_name': 'Zaid',
      'qm_join_with_camera': false,
    });
    expect(store.isLoaded, isFalse);
    await tester.pumpWidget(home(code: '49882'));
    await settle(tester);
    expect(find.byType(ZoomJoinSheet), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Zaid'), findsOneWidget);
    expect(find.text(appL10n.homeNameHint), findsNothing);
  });

  group('after that', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      app.setLanguage(AppLanguage.en);
      await store.load();
      await store.setJoinWithCamera(false);
      await store.setDisplayName('');
      maglis.setLocalDisplayName('');
    });
    tearDown(() => maglis.showSessionForTesting(null));

    Future<List<String>> openJoin(
      WidgetTester tester, {
      String? code,
      String name = '',
    }) async {
      final joined = <String>[];
      await open(
        tester,
        (context) => ZoomJoinSheet.show(
          context,
          initialCode: code,
          initialName: name,
          onJoin:
              ({
                required code,
                required displayName,
                required videoOn,
                required startMuted,
              }) async {
                joined.add(displayName);
                return MaglisJoinResult.success;
              },
        ),
      );
      return joined;
    }

    testWidgets('the first join asks for a name, before anything else', (
      tester,
    ) async {
      sized(tester);
      final joined = await openJoin(tester, code: '49882');
      await shoot(tester, 'join_first');
      expect(hasFocus(tester, nameField), isTrue);
      expect(
        tester.getTopLeft(nameField).dy,
        lessThan(tester.getTopLeft(find.byType(TextField).last).dy),
      );

      await tester.enterText(nameField, '   ');
      await tester.tap(find.text(appL10n.meetingJoin).last);
      await settle(tester);
      expect(joined, isEmpty);
      expect(find.byType(ZoomJoinSheet), findsOneWidget);
      expect(find.text('   '), findsNothing);
      expect(find.text(appL10n.homeNameHint), findsOneWidget);
      await shoot(tester, 'join_missing');

      await tester.enterText(nameField, ' Umar ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(joined, isEmpty, reason: 'the keyboard never joins by itself');
      await shoot(tester, 'join_typed');
      await tester.tap(find.text(appL10n.meetingJoin).last);
      await settle(tester);
      expect(joined, ['Umar']);
      expect(find.byType(ZoomJoinSheet), findsNothing);
    });

    testWidgets('from the name the keyboard goes on to an empty code', (
      tester,
    ) async {
      sized(tester);
      await openJoin(tester);
      await tester.enterText(nameField, 'Umar');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await settle(tester);
      expect(hasFocus(tester, codeField), isTrue);
    });

    testWidgets('a saved name is filled in and only needs a tap', (
      tester,
    ) async {
      sized(tester);
      var joined = await openJoin(tester, code: '49882', name: 'Zaid');
      await shoot(tester, 'join_later');
      final saved = find.widgetWithText(TextField, 'Zaid');
      expect(hasFocus(tester, saved), isFalse);
      expect(find.text(appL10n.homeNameHint), findsNothing);
      await tester.tap(find.text(appL10n.meetingJoin).last);
      await settle(tester);
      expect(joined, ['Zaid']);

      // Emptied: they are shown what is missing.
      joined = await openJoin(tester, code: '49882', name: 'Zaid');
      await tester.enterText(saved, '');
      await tester.pump();
      await tester.tap(find.text(appL10n.meetingJoin).last);
      await settle(tester);
      expect(joined, isEmpty);
      expect(hasFocus(tester, nameField), isTrue);
      expect(find.text(appL10n.homeNameHint), findsOneWidget);
    });

    testWidgets('a new meeting asks once', (tester) async {
      sized(tester);
      ZoomNewMeetingResult? result;
      Future<void> show() => open(
        tester,
        (context) async =>
            result = await ZoomNewMeetingSheet.show(context, pmiCode: '12345'),
      );
      await show();
      await shoot(tester, 'new_first');
      expect(hasFocus(tester, nameField), isTrue);
      await tester.tap(find.text(appL10n.prejoinStart));
      await settle(tester);
      expect(result, isNull);
      await tester.enterText(nameField, 'Umar');
      await tester.pump();
      await tester.tap(find.text(appL10n.prejoinStart));
      await settle(tester);
      expect(result?.title, "Umar's meeting");
      expect(store.displayName, 'Umar');

      await show();
      expect(nameField, findsNothing);
      await tester.tap(find.text(appL10n.prejoinStart));
      await settle(tester);
      expect(result?.title, "Umar's meeting");
    });

    testWidgets('a meeting that starts at one tap asks too', (tester) async {
      sized(tester, const Size(420, 1500));
      await tester.pumpWidget(home());
      await settle(tester);
      final start = find.text(appL10n.homeStart).first;
      await tester.tap(start);
      await settle(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      await shoot(tester, 'dialog');

      // Without a name there is nothing to save, and no meeting.
      await tester.tap(find.text(appL10n.save));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text(appL10n.cancel));
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(maglis.isStarting, isFalse);

      await tester.tap(start);
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'Umar');
      await tester.pump();
      await tester.tap(find.text(appL10n.save));
      await tester.pump();
      await tester.pump();
      expect(store.displayName, 'Umar');
      expect(maglis.isStarting, isTrue);
      unawaited(maglis.cancelStart(code: ''));
      await settle(tester);
      expect(maglis.inSession, isFalse);
    });

    testWidgets('it can be changed during a meeting', (tester) async {
      sized(tester);
      await store.setDisplayName('Umr');
      maglis.setLocalDisplayName('Umr');
      final net = FakeNetwork()
        ..remotePeerIds = ['b']
        ..participantCount = 2;
      final session = MaglisActiveSession(
        roomCode: '49882',
        localPeerId: 'a',
        net: net,
        page: 1,
        cursor: (surah: 1, ayah: 1, word: null),
      )..peerMetas['b'] = const MaglisPeerMeta(displayName: 'Zaid');
      maglis.showSessionForTesting(session);
      await tester.pumpWidget(host(const ZoomParticipantsSheet()));
      await settle(tester);
      await shoot(tester, 'people');
      expect(find.byIcon(Icons.edit_rounded), findsOneWidget);

      await tester.tap(find.text('Zaid'));
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing, reason: 'not theirs');

      await tester.tap(find.text('Umr'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'Umar');
      await tester.pump();
      final told = net.asked.where((s) => s == #sendPacket).length;
      await tester.tap(find.text(appL10n.save));
      await settle(tester);
      expect(find.text('Umar'), findsOneWidget);
      expect(session.sharedMeta?.displayName, 'Umar');
      expect(net.asked.where((s) => s == #sendPacket), hasLength(told + 1));
      expect(store.displayName, 'Umar');
    });

    testWidgets('it fits in every language on a small phone', (tester) async {
      sized(tester, const Size(320, 600));
      for (final lang in AppLanguage.values) {
        app.setLanguage(lang);
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await openJoin(tester, code: '49882');
        await tester.tap(find.text(appL10n.meetingJoin).last);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: lang.name);
        expect(nameField.hitTestable(), findsOneWidget, reason: lang.name);
        expect(find.text(appL10n.homeNameHint), findsOneWidget);
        if (lang == AppLanguage.ar) await shoot(tester, 'join_ar_keyboard');

        await open(
          tester,
          (context) => ZoomNewMeetingSheet.show(context, pmiCode: '12345'),
        );
        expect(tester.takeException(), isNull, reason: lang.name);
        expect(nameField.hitTestable(), findsOneWidget, reason: lang.name);
        tester.view.resetViewInsets();
      }
    });
  });
}
