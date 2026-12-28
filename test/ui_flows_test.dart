import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_tarteel/quran_tarteel.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/core/app_state.dart';
import 'package:the_great_quran/core/surah_names.dart';
import 'package:the_great_quran/l10n/l10n.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/ui/design/app_theme.dart';
import 'package:the_great_quran/ui/feature_hints.dart';
import 'package:the_great_quran/ui/onboarding_screen.dart';
import 'package:the_great_quran/ui/splash_screen.dart';
import 'package:the_great_quran/ui/widgets/dialogs/dialog_service.dart';
import 'package:the_great_quran/ui/widgets/dialogs/error_detail_dialog.dart';
import 'package:the_great_quran/ui/widgets/dialogs/settings_sheet.dart';
import 'package:the_great_quran/ui/widgets/dialogs/surah_picker_sheet.dart';
import 'package:the_great_quran/ui/widgets/mic_bar.dart';
import 'package:the_great_quran/ui/widgets/quran_words.dart';

import 'fakes.dart';

final AppState app = AppState.instance;
final FeatureHints hints = FeatureHints.instance;

void setLanguage(AppLanguage lang) {
  app.setLanguage(lang);
}

/// A page with one button that runs [open].
Widget page(void Function(BuildContext) open) => ListenableBuilder(
      listenable: app.themeAndLanguageListenable,
      builder: (_, _) => MaterialApp(
        theme: AppThemeBuilder.themeFor(app.theme, app.colors, app.isDarkMode),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => open(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

void main() {
  // Text is only as wide as on a phone in the app's own fonts; the test font is
  // far wider and reports overflows that nobody can see.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final (family, file) in const [
      ('HafsSmart', 'HafsSmart_08'),
      ('onest', 'Onest-Variable'),
      ('vazirmatn', 'Vazirmatn-Variable'),
    ]) {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/fonts/$file.ttf')))
          .load();
    }
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    setLanguage(AppLanguage.en);
    await hints.reset();
    // A widget test has its own clock and must open the preferences itself.
    SharedPreferences.setMockInitialValues({});
  });

  group('feature hints', () {
    /// How often [hint] is offered over many visits to its place.
    Future<int> timesShown(FeatureHint hint, HintPlace place) async {
      int shown = 0;
      for (int visit = 0; visit < 60; visit++) {
        if (await hints.show(hint)) shown++;
        hints.dismiss();
      }
      return shown;
    }

    test('come back at every visit until they are used', () async {
      expect(await timesShown(FeatureHint.voiceSearch, HintPlace.reading), 60);
    });

    test('using a feature once is enough', () async {
      await hints.used(FeatureHint.meeting);
      expect(hints.isNeeded(FeatureHint.meeting), isFalse);
      expect(await timesShown(FeatureHint.meeting, HintPlace.reading), 0);
    });

    test('show one at a time, but a yellow word takes over', () async {
      expect(await hints.offer(HintPlace.reciting), isTrue);
      expect(await hints.offer(HintPlace.reciting), isFalse);
      expect(await hints.offer(HintPlace.yellowWord), isTrue);
      expect(hints.value, FeatureHint.yellowWord);
    });

    test('what "How to use" explains does not float over the page', () async {
      for (final hint in FeatureHint.values) {
        if (hint.place != HintPlace.guide) await hints.used(hint);
      }
      for (final place in HintPlace.values) {
        if (place == HintPlace.guide) continue;
        expect(await hints.offer(place), isFalse, reason: place.name);
      }
    });

    test('every feature has a place and both languages', () {
      final arabic = lookupAppLocalizations(AppLanguage.ar.locale);
      final english = lookupAppLocalizations(AppLanguage.en.locale);
      for (final hint in FeatureHint.values) {
        expect(hint.title(arabic), matches('[\u0621-\u064A]'));
        expect(hint.body(arabic), matches('[\u0621-\u064A]'));
        expect(hint.title(english), isNot(matches('[\u0621-\u064A]')));
        expect(hint.body(english), isNot(matches('[\u0621-\u064A]')));
      }
    });

    testWidgets('card waits, runs its action and leaves', (tester) async {
      int opened = 0;
      hints.actions = {FeatureHint.voiceSearch: () => opened++};
      addTearDown(() => hints.actions = const {});
      // Leaves voice search as the only hint to show.
      for (final hint in FeatureHint.values) {
        if (hint == FeatureHint.voiceSearch) continue;
        await hints.used(hint);
        await hints.used(hint);
      }
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: FeatureHintCard(
              place: HintPlace.reading,
            ),
          ),
        ),
      );
      expect(find.text('Try'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text(FeatureHint.voiceSearch.title(appL10n)), findsOneWidget);
      await tester.tap(find.text('Try'));
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(find.text(FeatureHint.voiceSearch.title(appL10n)), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('onboarding', () {
    testWidgets('runs once, in the chosen language, to the last page', (
      tester,
    ) async {
      // The first picture is a verse, read from the app's files.
      await tester.runAsync(QuranWords.ensureWordsLoaded);
      await tester.pumpWidget(page(OnboardingScreen.showIfNeeded));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Quran Meeting'), findsOneWidget);
      await tester.tap(find.text(AppLanguage.en.nativeName));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppLanguage.ar.nativeName));
      await tester.pumpAndSettle();
      expect(find.text('اجتماع القرآن'), findsOneWidget);
      for (int i = 0; i < 2; i++) {
        await tester.tap(find.text('التالي'));
        // The recording waveform in the demo never settles.
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
      }
      await tester.tap(find.text(appL10n.introStart));
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsNothing);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsNothing);
    });

    testWidgets('stays away once seen', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({OnboardingScreen.doneKey: true});
      await tester.pumpWidget(page(OnboardingScreen.showIfNeeded));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsNothing);
    });
  });

  group('meeting', () {
    group('who comes and goes', () {
      final maglis = MaglisController.instance;

      MaglisActiveSession meeting() => MaglisActiveSession(
            roomCode: '49882',
            localPeerId: 'me',
            net: FakeNetwork(),
            page: 1,
            cursor: (surah: 1, ayah: 1, word: null),
          );

      tearDown(() {
        maglis
          ..onPeerJoined = null
          ..onPeerLeft = null
          ..showSessionForTesting(null);
        MaglisController.now = () => DateTime.now().millisecondsSinceEpoch;
      });

      test('those already in the room are no news to who joins it', () {
        int time = 1000000, told = 0;
        MaglisController.now = () => time;
        final session = meeting()..joinedTs = time;
        maglis
          ..onPeerJoined = (() => told++)
          ..showSessionForTesting(session);
        time += 3000;
        maglis.peerJoinedForTesting();
        expect(told, 0);
        time += 6000;
        maglis.peerJoinedForTesting();
        expect(told, 1);
        maglis.showSessionForTesting(meeting()); // Our own room.
        maglis.peerJoinedForTesting();
        expect(told, 2);
      });
    });

  });

  group('bottom bar', () {
    Widget bar(
      List<String> taps, {
      bool recording = false,
      bool meeting = false,
    }) =>
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: BottomActionBar(
                isRecording: recording,
                c: app.colors,
                onMic: () => taps.add('mic'),
                isBlur: false,
                onToggleBlur: () => taps.add('hide'),
                isTajweed: true,
                onToggleTajweed: () => taps.add('tajweed'),
                surahName: 'Al-Kahf',
                onSurahTap: () => taps.add('surah'),
                isInMaglis: meeting,
                onReturnToMeeting: () => taps.add('back'),
                onMaglisExitTap: () => taps.add('leave'),
                maglisPeerCount: 3,
              ),
            ),
          ),
        );

    testWidgets('each mode has its buttons, and the mic never moves', (
      tester,
    ) async {
      final taps = <String>[];
      Offset? mic;
      for (final (recording, meeting, buttons) in [
        (false, false, {
          'Recite': 'mic',
          'Hide Verses': 'hide',
          'Tajweed Rules': 'tajweed',
          'Choose surah': 'surah',
          'Quran meeting': 'back',
        }),
        (true, false, {
          'Stop reciting': 'mic',
          'Hide Verses': 'hide',
          'Tajweed Rules': 'tajweed',
          'Choose surah': 'surah',
          'Quran meeting': 'back',
        }),
        (false, true, {
          'Recite': 'mic',
          'Hide Verses': 'hide',
          'Tajweed Rules': 'tajweed',
          'Choose surah': 'surah',
          'Back to meeting': 'back',
          'Leave meeting': 'leave',
        }),
      ]) {
        await tester.pumpWidget(
          bar(taps, recording: recording, meeting: meeting),
        );
        // The recording waveform never settles.
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        for (final MapEntry(key: label, value: action) in buttons.entries) {
          taps.clear();
          await tester.tap(find.byTooltip(label));
          await tester.pump(const Duration(milliseconds: 200));
          expect(taps, [action], reason: label);
        }
        final center = tester.getCenter(find.byTooltip(buttons.keys.first));
        mic ??= center;
        expect(center.dy, mic.dy);
        expect(center.dx, mic.dx);
      }
      await tester.pumpWidget(bar(taps));
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('the button a hint talks about glows', (tester) async {
      Finder glowing() => find.byWidgetPredicate(
            (w) => w is HintGlow && w.hints.contains(hints.value),
          );
      final settings = [
        for (final hint in FeatureHint.values)
          if (hint != FeatureHint.meeting) hint,
      ];
      for (final hint in settings) {
        await hints.used(hint);
        await hints.used(hint);
      }
      await tester.pumpWidget(bar([]));
      expect(await hints.offer(HintPlace.reading), isTrue);
      await tester.pump();
      expect(glowing(), findsOneWidget);
      expect(
        find.descendant(
          of: find.byTooltip('Quran meeting'),
          matching: glowing(),
        ),
        findsOneWidget,
      );
      hints.dismiss();
      await tester.pump(const Duration(milliseconds: 400));
    });
  });

  testWidgets('tips inside sheets return until they are closed', (
    tester,
  ) async {
    Future<bool> visit() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InlineHint(
              FeatureHint.searchBySpeaking,
              key: UniqueKey(),
              padding: EdgeInsets.zero,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return find.text(FeatureHint.searchBySpeaking.body(appL10n)).evaluate().isNotEmpty;
    }

    for (int i = 0; i < 5; i++) {
      expect(await visit(), isTrue);
    }
    await tester.tap(find.byTooltip(appL10n.close));
    await tester.pumpAndSettle();
    expect(await visit(), isFalse);
  });

  testWidgets('the splash keeps its words apart on every screen', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final size in const [
      Size(320, 480),
      Size(390, 844),
      Size(780, 360),
      Size(1024, 768),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(const MaterialApp(home: SplashScreen()));
      final logo = tester.getRect(find.byWidget(SplashScreen.logo));
      final line = tester.getRect(find.byType(LinearProgressIndicator));
      final name = tester.getRect(find.byWidget(SplashScreen.name));
      expect(logo.top, greaterThan(0), reason: '$size');
      expect(logo.bottom, lessThanOrEqualTo(line.top), reason: '$size');
      expect(line.bottom, lessThan(name.top), reason: '$size');
      expect(name.center.dx, size.width / 2);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(
      const MaterialApp(home: SplashScreen(error: 'No files')),
    );
    expect(find.text('No files'), findsOneWidget);
  });

  testWidgets('settings keep their original entries and height', (
    tester,
  ) async {
    await tester.pumpWidget(page(DialogService.showSettings));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // Joining muted, joining with the camera, Theme, Language, Download
    // recitations, and Telegram.
    expect(find.byType(SettingTile), findsNWidgets(6));
    for (final label in [
      'Theme',
      'Language',
      'Download recitations',
      'How to use',
      'Reset settings',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    final double screen = tester.getSize(find.byType(MaterialApp)).height;
    expect(
      tester.getSize(find.byType(AppBottomSheet)).height,
      lessThanOrEqualTo(screen * 0.78 + 0.5),
    );
    await tester.ensureVisible(find.text('How to use'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('How to use'));
    await tester.pumpAndSettle();
    expect(find.byType(FeatureGuideSheet), findsOneWidget);
  });

  testWidgets('surah search accepts loose spelling and both numerals', (
    tester,
  ) async {
    int? picked;
    await tester.pumpWidget(
      page(
        (context) => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (_) => SurahPickerSheet(
            current: 1,
            isRecording: false,
            isVoiceSearching: false,
            onToggleRecord: () {},
            onVoiceSearchToggle: () {},
            onPick: (s, {ayah}) {
              picked = s;
              Navigator.of(context).pop();
            },
          ),
        ),
      ),
    );
    for (final (query, surah) in [
      ('الاخلاص', 112),
      ('kahf', 18),
      ('١١٤', 114),
      ('113', 113),
    ]) {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      await tester.tap(find.text(SurahNames.english(surah)));
      await tester.pumpAndSettle();
      expect(picked, surah, reason: query);
    }
  });

  testWidgets('without recognition the surah list has no voice search', (
    tester,
  ) async {
    for (final canSearch in [true, false]) {
      await tester.pumpWidget(
        page(
          (context) => DialogService.showSurahPicker(
            context,
            current: 1,
            isRecording: false,
            isVoiceSearching: false,
            onToggleRecord: () {},
            onVoiceSearchToggle: canSearch ? () {} : null,
            onPick: (_, {ayah}) {},
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        find.byIcon(Icons.mic_rounded),
        canSearch ? findsWidgets : findsNothing,
      );
      Navigator.of(tester.element(find.byType(SurahPickerSheet))).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('every sheet fits small phones, both languages, all themes', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    // The speed preview scrolls for ever unless motion is reduced.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final screens = <String, void Function(BuildContext)>{
      'settings': DialogService.showSettings,
      'guide': FeatureGuideSheet.show,
      'onboarding': OnboardingScreen.show,
      'tajweed': TajweedRulesDialog.show,
      'surahs': (context) => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            builder: (_) => SurahPickerSheet(
            current: 50,
            isRecording: false,
            isVoiceSearching: false,
            onToggleRecord: () {},
            onVoiceSearchToggle: () {},
            onPick: (_, {ayah}) {},
          ),
          ),
      'word': (context) => ErrorDetailDialog.show(
            context,
            word: 'ٱللَّهِ',
            surah: 1,
            ayah: 1,
            wordIndex: 1,
            errors: const [
              ReciterError(
                errorType: ErrorCategory.tajweed,
                speechErrorType: SpeechErrorType.replace,
                expectedPh: 'aa',
                predictedPh: 'a',
                expectedDuration: 0.8,
                actualDuration: 0.3,
                durationStatus: TajweedDurationStatus.underheld,
              ),
              ReciterError(
                errorType: ErrorCategory.normal,
                speechErrorType: SpeechErrorType.replace,
                expectedPh: 'ح',
                predictedPh: 'ه',
              ),
            ],
          ) ,
    };
    for (final size in const [Size(320, 568), Size(412, 915)]) {
      tester.view.physicalSize = size;
      for (final lang in AppLanguage.values) {
        for (final theme in AppTheme.values) {
          setLanguage(lang);
          app.setTheme(theme);
          for (final MapEntry(key: name, value: open) in screens.entries) {
            await tester.pumpWidget(KeyedSubtree(key: UniqueKey(), child: page(open)));
            await tester.tap(find.text('open'));
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '$name $size $lang $theme',
            );
          }
        }
      }
    }
    app.setTheme(AppTheme.white);
  });
}
