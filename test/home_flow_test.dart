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
import 'package:the_great_quran/ui/widgets/dialogs/dialog_base.dart';
import 'package:the_great_quran/ui/zoom/zoom_home_screen.dart';
import 'package:the_great_quran/ui/zoom/zoom_prejoin_sheets.dart';

import 'fakes.dart';

/// The way into a meeting: the home page, the preview and the code.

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

Widget host(Widget child, {double textScale = 1}) => RepaintBoundary(
  key: shotKey,
  child: MaterialApp(
    key: UniqueKey(),
    debugShowCheckedModeBanner: false,
    theme: AppThemeBuilder.themeFor(app.theme, app.colors, app.isDarkMode),
    builder: (context, page) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: Directionality(textDirection: app.lang.direction, child: page!),
    ),
    home: child,
  ),
);

Future<void> settle(WidgetTester tester) async {
  for (int i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  int returns = 0;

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

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    app
      ..setLanguage(AppLanguage.en)
      ..setTheme(AppTheme.white);
    returns = 0;
    await store.load();
    await store.setJoinWithCamera(false);
    await store.setDisplayName('Umar');
    await store.clearHistory();
    for (final item in store.schedules) {
      await store.deleteSchedule(item.code);
    }
  });
  tearDown(() => maglis.showSessionForTesting(null));

  void sized(WidgetTester tester, [Size size = const Size(360, 640)]) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  Widget home({double textScale = 1}) => host(
    ZoomHomeScreen(onOpenMushaf: () {}, onOpenActiveSession: () => returns++),
    textScale: textScale,
  );

  void meet({String code = '49882', String title = ''}) =>
      maglis.showSessionForTesting(
        MaglisActiveSession(
          roomCode: code,
          localPeerId: 'a',
          net: FakeNetwork()
            ..remotePeerIds = ['b']
            ..participantCount = 2,
          page: 1,
          cursor: (surah: 1, ayah: 1, word: null),
          title: title,
          isHost: true,
        ),
      );

  Future<void> earlier({required bool isHost, String code = '49882'}) =>
      store.recordMeeting(code: code, title: 'Fajr circle', isHost: isHost);

  /// Opens a sheet the way the app does, over another page.
  Future<void> open(
    WidgetTester tester,
    void Function(BuildContext) show, {
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      host(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => show(context),
              child: const Text('go'),
            ),
          ),
        ),
        textScale: textScale,
      ),
    );
    await tester.tap(find.text('go'));
    await settle(tester);
  }

  group('the preview', () {
    ZoomNewMeetingResult? result;

    Future<void> preview(WidgetTester tester, {double textScale = 1}) => open(
      tester,
      (context) async =>
          result = await ZoomNewMeetingSheet.show(context, pmiCode: '12345'),
      textScale: textScale,
    );

    setUp(() => result = null);

    testWidgets('shows only what everybody needs', (tester) async {
      sized(tester);
      await preview(tester);
      await shoot(tester, 'preview_small');
      expect(find.text(appL10n.prejoinMore), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(Switch), findsNothing);
      expect(find.textContaining('12 345'), findsNothing);
      for (final label in [appL10n.meetingMute, appL10n.roomStartVideo]) {
        final size = tester.getSize(find.byTooltip(label));
        expect(size.shortestSide, greaterThanOrEqualTo(56), reason: label);
      }
      await tester.tap(find.byTooltip(appL10n.meetingMute));
      await tester.pump();
      await tester.tap(find.text(appL10n.prejoinStart));
      await settle(tester);
      expect(result?.title, "Umar's meeting");
      expect(result?.startMuted, isTrue);
      expect(result?.videoOn, isFalse);
      expect(result?.usePmi, isFalse);
      expect(result?.asksBeforeJoin, isFalse);
    });

    testWidgets('says on the closed row what is not as usual', (tester) async {
      sized(tester);
      await preview(tester);
      final more = find.text(appL10n.prejoinMore);
      Future<void> toggle(String option) async {
        await tester.tap(find.widgetWithText(SwitchListTile, option));
        await tester.pump();
      }

      await tester.tap(more);
      await settle(tester);
      await shoot(tester, 'preview_open_small');
      expect(find.byType(Switch).hitTestable(), findsNWidgets(2));
      await tester.enterText(find.byType(TextField), 'Surah Al-Mulk');
      await toggle(appL10n.prejoinUsePersonal);
      await toggle(appL10n.roomAskToJoin);
      await tester.tap(more);
      await settle(tester);
      await shoot(tester, 'preview_changed_small');
      expect(find.byType(Switch), findsNothing);
      expect(find.text('Surah Al-Mulk'), findsOneWidget);
      expect(find.textContaining('12 345'), findsOneWidget);
      expect(find.text(appL10n.roomAskToJoin), findsOneWidget);

      // Back to normal there is nothing to say about it.
      await tester.tap(more);
      await settle(tester);
      expect(find.text('Surah Al-Mulk'), findsOneWidget, reason: 'kept');
      await toggle(appL10n.prejoinUsePersonal);
      await tester.tap(more);
      await settle(tester);
      expect(find.textContaining('12 345'), findsNothing);

      await tester.tap(find.text(appL10n.prejoinStart));
      await settle(tester);
      expect(result?.title, 'Surah Al-Mulk');
      expect(result?.usePmi, isFalse);
      expect(result?.asksBeforeJoin, isTrue);
    });

    testWidgets('a screen reader hears whether the options are open', (
      tester,
    ) async {
      sized(tester);
      final handle = tester.ensureSemantics();
      await preview(tester);
      final row = find.ancestor(
        of: find.text(appL10n.prejoinMore),
        matching: find.byType(ListTile),
      );
      expect(
        tester.getSemantics(row),
        isSemantics(isButton: true, hasExpandedState: true, isExpanded: false),
      );
      await tester.tap(row);
      await settle(tester);
      expect(
        tester.getSemantics(row),
        isSemantics(hasExpandedState: true, isExpanded: true),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('tells somebody in a meeting that they are in one', (
      tester,
    ) async {
      sized(tester);
      await preview(tester);
      expect(find.text(appL10n.meetingAlreadyInOther), findsNothing);
      meet();
      await preview(tester);
      expect(find.text(appL10n.meetingAlreadyInOther), findsOneWidget);
      await shoot(tester, 'preview_other');
    });
  });

  group('the code', () {
    final joined = <String>[];
    var answer = MaglisJoinResult.success;

    setUp(() {
      joined.clear();
      answer = MaglisJoinResult.success;
    });

    Future<void> openJoin(WidgetTester tester, {double textScale = 1}) => open(
      tester,
      (context) => ZoomJoinSheet.show(
        context,
        initialName: 'Umar',
        onJoin:
            ({
              required code,
              required displayName,
              required videoOn,
              required startMuted,
            }) async {
              joined.add(code);
              return answer;
            },
      ),
      textScale: textScale,
    );

    // The name is the other one.
    Finder codeField() => find.byType(TextField).first;
    EditableTextState editing(WidgetTester tester) => tester.state(
      find.descendant(of: codeField(), matching: find.byType(EditableText)),
    );
    String shown(WidgetTester tester) => editing(tester).textEditingValue.text;
    bool isReady(WidgetTester tester) =>
        tester.widget<AppButton>(find.byType(AppButton)).onPressed != null;

    /// Pastes the way the menu of the field does, at the cursor.
    Future<void> paste(WidgetTester tester, String text) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => switch (call.method) {
          'Clipboard.getData' => {'text': text},
          'Clipboard.hasStrings' => {'value': true},
          _ => null,
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await editing(tester).pasteText(SelectionChangedCause.toolbar);
      await tester.pump();
    }

    /// Letter by letter, as from the keyboard of a computer.
    Future<void> type(WidgetTester tester, String text) async {
      for (final letter in text.split('')) {
        final value = editing(tester).textEditingValue;
        tester.testTextInput.updateEditingValue(
          value.replaced(value.selection, letter),
        );
        await tester.pump();
      }
    }

    void put(WidgetTester tester, String text) => editing(tester)
        .userUpdateTextEditingValue(
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          ),
          SelectionChangedCause.keyboard,
        );

    testWidgets('opens the number keyboard and is ready with five digits', (
      tester,
    ) async {
      sized(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await openJoin(tester);
      await shoot(tester, 'join_empty_keyboard');
      final field = tester.widget<TextField>(codeField());
      expect(field.keyboardType, TextInputType.number);
      expect(editing(tester).widget.focusNode.hasFocus, isTrue);
      expect(isReady(tester), isFalse);
      await type(tester, '4988');
      expect(isReady(tester), isFalse);
      await type(tester, '2');
      expect(isReady(tester), isTrue);
      await type(tester, '7');
      expect(shown(tester), '49882', reason: 'one too many');
      expect(find.text(appL10n.meetingEnterCode), findsNothing);
      await shoot(tester, 'join_ready_keyboard');
      await tester.tap(find.text(appL10n.meetingJoin).last);
      await settle(tester);
      expect(joined, ['49882']);
    });

    testWidgets('finds the code in whatever is pasted', (tester) async {
      sized(tester);
      final invite = MeetingStore.buildInviteText(
        code: '49882',
        title: 'Room 10203',
        timeLabel: '7:30 PM',
      );
      for (final text in [
        '49882',
        ' 49 882 ',
        '49-882',
        '٤٩٨٨٢',
        '۴۹۸۸۲',
        'https://natlu.pages.dev/49882',
        'https://natlu.pages.dev/m/49882?from=chat',
        'natlu.pages.dev/49882',
        'natlu://maglis/49882',
        'Salam! Join us at 19:30, code 49882.',
        'رمز الاجتماع: ٤٩٨٨٢',
        invite,
      ]) {
        // Also over an older code, and after the first digits of one.
        for (final before in ['', '12', '12345']) {
          await openJoin(tester);
          put(tester, before);
          await tester.pump();
          await paste(tester, text);
          expect(isReady(tester), isTrue, reason: '"$before" + "$text"');
          await tester.tap(find.text(appL10n.meetingJoin).last);
          await settle(tester);
          expect(joined, ['49882'], reason: '"$before" + "$text"');
          joined.clear();
        }
      }
    });

    testWidgets('a link can be typed, too', (tester) async {
      sized(tester);
      for (final link in [
        'https://natlu.pages.dev/49882',
        'natlu.pages.dev/49882',
        'http://localhost:8080/#/49882',
      ]) {
        await openJoin(tester);
        await type(tester, link.substring(0, 12));
        expect(shown(tester), link.substring(0, 12));
        expect(find.text(appL10n.meetingEnterCode), findsNothing);
        await type(tester, link.substring(12, link.length - 1));
        expect(isReady(tester), isFalse, reason: link);
        await type(tester, link.substring(link.length - 1));
        expect(shown(tester), '49882', reason: link);
        expect(isReady(tester), isTrue);
      }
      // A mistake in it can be taken back.
      await openJoin(tester);
      await type(tester, 'https://m');
      put(tester, 'https://');
      expect(shown(tester), 'https://');
    });

    testWidgets('takes Arabic and Persian digits', (tester) async {
      sized(tester);
      for (final digits in ['٤٩٨٨٢', '۴۹۸۸۲']) {
        await openJoin(tester);
        await type(tester, digits);
        expect(shown(tester), digits);
        expect(isReady(tester), isTrue);
        await tester.tap(find.text(appL10n.meetingJoin).last);
        await settle(tester);
      }
      expect(joined, ['49882', '49882']);
    });

    testWidgets('says beside the field what is wrong', (tester) async {
      sized(tester);
      await openJoin(tester);
      void isBeside(String error) {
        expect(
          find.descendant(of: codeField(), matching: find.text(error)),
          findsOneWidget,
          reason: error,
        );
      }

      await type(tester, '49x');
      expect(shown(tester), '49');
      isBeside(appL10n.meetingEnterCode);
      await settle(tester);
      await shoot(tester, 'join_letter');
      await type(tester, '8');
      expect(find.text(appL10n.meetingEnterCode), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      isBeside(appL10n.meetingEnterCode);

      for (final nothing in ['Salam!', '1234567', 'https://example.com']) {
        await paste(tester, nothing);
        expect(shown(tester), '498', reason: nothing);
        isBeside(appL10n.meetingNoCode);
        await tester.tap(find.byTooltip(appL10n.meetingPaste));
        await tester.pump();
        isBeside(appL10n.meetingNoCode);
      }

      await type(tester, '82');
      expect(find.text(appL10n.meetingNoCode), findsNothing);
      answer = MaglisJoinResult.notFound;
      await tester.tap(find.text(appL10n.meetingJoin).last);
      await settle(tester);
      isBeside(appL10n.meetingNotFound);
      await shoot(tester, 'join_not_found');

      // No fault of the code.
      answer = MaglisJoinResult.full;
      await tester.tap(find.text(appL10n.meetingJoin).last);
      await settle(tester);
      expect(find.text(appL10n.meetingNotFound), findsNothing);
      expect(find.text(appL10n.meetingFullMax), findsOneWidget);
    });
  });

  group('the home page', () {
    testWidgets('shows a clean empty upcoming state before the first meeting', (
      tester,
    ) async {
      sized(tester);
      await tester.pumpWidget(home());
      await settle(tester);
      await shoot(tester, 'home_empty_small');
      expect(find.text(appL10n.homeNoSchedule), findsOneWidget);
      expect(find.text(appL10n.homeNoScheduleBody), findsOneWidget);
      expect(find.text(appL10n.homeLinkTitle), findsNothing);
      final newMeeting = find.text(appL10n.meetingNew);
      expect(
        newMeeting.hitTestable(),
        findsOneWidget,
        reason: 'without scrolling',
      );
      await tester.tap(newMeeting);
      await settle(tester);
      expect(find.byType(ZoomNewMeetingSheet), findsOneWidget);
      Navigator.pop(tester.element(find.byType(ZoomNewMeetingSheet)));
      await settle(tester);

      await earlier(isHost: true);
      await tester.pump();
      expect(find.text(appL10n.homeNoScheduleBody), findsOneWidget);
    });

    testWidgets('a code reads from left to right in Arabic, too', (
      tester,
    ) async {
      sized(tester);
      app.setLanguage(AppLanguage.ar);
      final code = store.personalMeetingId;
      await store.recordMeeting(code: code, title: 'حلقة الفجر', isHost: true);
      await tester.pumpWidget(home());
      await settle(tester);
      final text = meetingCodeText(appL10n, code);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.textContaining(text),
          matching: find.byType(RichText),
        ),
      );
      double left(int digit) => paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: digit, extentOffset: digit + 1),
          )
          .single
          .left;
      final first = paragraph.text.toPlainText().indexOf(appL10n.digits(code[0]));
      // Five digits, and the space after the second one.
      final places = [for (final i in [0, 1, 3, 4, 5]) left(first + i)];
      expect(places, [...places]..sort());
    });

    testWidgets('begins with the way back to the meeting', (tester) async {
      sized(tester);
      await tester.pumpWidget(home());
      await settle(tester);
      final back = find.text(appL10n.dockBackToMeeting);
      expect(back, findsNothing);
      meet(title: 'Fajr circle');
      await tester.pump();
      await shoot(tester, 'home_ongoing_small');
      expect(find.text('Fajr circle'), findsOneWidget);
      for (final tab in [appL10n.homeMeetings, appL10n.homeFriends]) {
        await tester.tap(find.text(tab).last);
        await tester.pump();
        for (final element in find.byType(Text).evaluate()) {
          expect(
            tester.getTopLeft(find.byWidget(element.widget)).dy,
            greaterThanOrEqualTo(tester.getTopLeft(back).dy),
            reason: '${element.widget}',
          );
        }
      }
      final bar = find.ancestor(of: back, matching: find.byType(InkWell));
      expect(tester.getTopLeft(bar).dy, 0);
      expect(tester.getSize(bar).height, greaterThanOrEqualTo(48));
      await tester.tap(back);
      expect(returns, 1);
      maglis.showSessionForTesting(null);
      await tester.pump();
      expect(back, findsNothing);
    });

    testWidgets('an earlier meeting begins again at one press', (
      tester,
    ) async {
      sized(tester, const Size(420, 900));
      await earlier(isHost: true);
      await tester.pumpWidget(home());
      await settle(tester);
      await tester.tap(find.text('Fajr circle'));
      await tester.pump();
      await tester.pump();
      expect(maglis.isStarting, isTrue);
      expect(maglis.isJoining, isFalse);
      unawaited(maglis.cancelStart(code: ''));
      for (int i = 0; i < 100 && maglis.isStarting; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(maglis.isStarting, isFalse);

      // Somebody else's is joined, with its code filled in.
      await store.clearHistory();
      await earlier(isHost: false);
      await tester.pumpWidget(home());
      await settle(tester);
      await tester.tap(find.text('Fajr circle'));
      await settle(tester);
      expect(find.byType(ZoomJoinSheet), findsOneWidget);
      expect(find.widgetWithText(TextField, '49882'), findsOneWidget);
    });

    testWidgets('one press never ends the meeting they are in', (
      tester,
    ) async {
      sized(tester, const Size(420, 900));
      for (final isHost in [true, false]) {
        await store.clearHistory();
        await earlier(isHost: isHost);
        meet();
        returns = 0;
        await tester.pumpWidget(home());
        await settle(tester);
        await tester.tap(find.text('Fajr circle'));
        await settle(tester);
        expect(returns, 1, reason: 'it is this one');
        expect(find.byType(ZoomJoinSheet), findsNothing);
      }

      await store.clearHistory();
      await earlier(isHost: true, code: '55555');
      await tester.pump();
      for (final start in [
        find.text('Fajr circle'),
        find.text(appL10n.homeStart).first,
      ]) {
        await tester.tap(start);
        await tester.pump();
        expect(find.text(appL10n.meetingAlreadyInOther), findsOneWidget);
        expect(maglis.isStarting, isFalse);
        expect(maglis.roomCode, '49882');
        ScaffoldMessenger.of(tester.element(start)).removeCurrentSnackBar();
        await tester.pump();
      }
      expect(returns, 1);
    });

    testWidgets('everything can be pressed and has a name', (tester) async {
      sized(tester);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(home());
      await settle(tester);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await earlier(isHost: true);
      meet();
      await tester.pumpWidget(home());
      await settle(tester);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });

  testWidgets('all of it fits in every language with large text', (
    tester,
  ) async {
    for (final lang in AppLanguage.values) {
      app.setLanguage(lang);
      for (final size in const [Size(320, 600), Size(844, 390)]) {
        sized(tester, size);
        final reason = '${lang.name} $size';
        await store.clearHistory();
        await tester.pumpWidget(home(textScale: 1.6));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: reason);
        await earlier(isHost: true);
        meet(title: 'Fajr circle');
        await tester.pumpWidget(home(textScale: 1.6));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: reason);

        await open(
          tester,
          (context) => ZoomNewMeetingSheet.show(context, pmiCode: '12345'),
          textScale: 1.6,
        );
        await tester.ensureVisible(find.text(appL10n.prejoinMore));
        await tester.tap(find.text(appL10n.prejoinMore));
        await settle(tester);
        for (final i in [0, 1]) {
          await tester.ensureVisible(find.byType(Switch).at(i));
          await tester.pump();
          await tester.tap(find.byType(Switch).at(i));
          await tester.pump();
        }
        await tester.ensureVisible(find.text(appL10n.prejoinMore));
        await tester.pump();
        await tester.tap(find.text(appL10n.prejoinMore));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: reason);
        maglis.showSessionForTesting(null);
      }
    }
  });

  testWidgets('shots', skip: shots == null, (tester) async {
    const sizes = {
      'small': Size(360, 640),
      'large': Size(430, 932),
      'tablet': Size(1024, 768),
    };
    for (final lang in [AppLanguage.en, AppLanguage.ar]) {
      for (final theme in [AppTheme.white, AppTheme.black]) {
        for (final MapEntry(key: device, value: size) in sizes.entries) {
          app
            ..setLanguage(lang)
            ..setTheme(theme);
          sized(tester, size);
          final name = '${device}_${lang.name}_${theme.name}';
          await store.clearHistory();
          await tester.pumpWidget(home());
          await settle(tester);
          await shoot(tester, 'home_empty_$name');

          await earlier(isHost: false, code: '55555');
          await earlier(isHost: true);
          await store.addSchedule(
            const MeetingScheduleItem(
              code: '67890',
              title: 'Evening Halaqa',
              hour: 19,
              minute: 30,
              recurrence: MeetingRecurrenceType.weekly,
            ),
          );
          meet(title: 'Fajr circle');
          await tester.pumpWidget(home());
          await settle(tester);
          await shoot(tester, 'home_full_$name');
          await store.deleteSchedule('67890');
          maglis.showSessionForTesting(null);

          await open(
            tester,
            (context) => ZoomNewMeetingSheet.show(context, pmiCode: '12345'),
          );
          await shoot(tester, 'preview_$name');
          await tester.tap(find.text(appL10n.prejoinMore));
          await settle(tester);
          for (final option in [
            appL10n.prejoinUsePersonal,
            appL10n.roomAskToJoin,
          ]) {
            await tester.tap(find.widgetWithText(SwitchListTile, option));
          }
          await settle(tester);
          await shoot(tester, 'preview_open_$name');
          await tester.tap(find.text(appL10n.prejoinMore));
          await settle(tester);
          await shoot(tester, 'preview_changed_$name');

          await open(
            tester,
            (context) => ZoomJoinSheet.show(
              context,
              initialName: 'Umar',
              onJoin:
                  ({
                    required code,
                    required displayName,
                    required videoOn,
                    required startMuted,
                  }) async => MaglisJoinResult.notFound,
            ),
          );
          await shoot(tester, 'join_$name');
          await tester.enterText(find.byType(TextField).first, '49882');
          await tester.pump();
          await tester.tap(find.text(appL10n.meetingJoin).last);
          await settle(tester);
          await shoot(tester, 'join_wrong_$name');
        }
      }
    }
  });
}
