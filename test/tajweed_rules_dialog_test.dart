import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_tarteel/quran_tarteel.dart' show MatchingStrictness;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/core/app_state.dart';
import 'package:the_great_quran/l10n/l10n.dart';
import 'package:the_great_quran/ui/widgets/dialogs/tajweed_rules_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Once: the app keeps the first storage it opens.
  setUpAll(() => SharedPreferences.setMockInitialValues({}));

  setUp(() {
    final app = AppState.instance;
    app.setLanguage(AppLanguage.en);
    app.setMode(AppMode.tajweed);
    app.setTajweedConfig(
      AppState.defaultTajweedConfig.copyWith(checkTashkeel: true),
    );
    app.setMatchingStrictness(MatchingStrictness.general);
  });

  tearDown(() {
    AppState.instance.dismissBanner();
  });

  Future<void> openDialog(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => TajweedRulesDialog.show(context),
              child: const Text('OpenTajweed'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OpenTajweed'));
    await tester.pumpAndSettle();
  }

  testWidgets('Primary mode displays all 6 Tajweed rules including Qalqalah', (
    tester,
  ) async {
    await openDialog(tester);

    expect(find.text('Tashkeel (Diacritics)'), findsOneWidget);
    expect(find.text('Makharij & Letters'), findsOneWidget);
    expect(find.text('Madd (Elongations)'), findsOneWidget);
    expect(find.text('Ghunnah (Nasalization)'), findsOneWidget);
    expect(find.text('Qalqalah (Echo)'), findsOneWidget);
    expect(find.text('Shaddah (Gemination)'), findsOneWidget);
    // Everything is in view without scrolling.
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).last);
    expect(scroll.position.maxScrollExtent, 0);
  });

  testWidgets('a model without Qalqalah hides only that rule', (tester) async {
    AppState.instance.canCheckQalqalah = () => false;
    addTearDown(() => AppState.instance.canCheckQalqalah = () => true);

    await openDialog(tester);

    expect(find.text('Recitation check'), findsOneWidget);
    expect(find.text('Qalqalah (Echo)'), findsNothing);
    expect(find.text('Tashkeel (Diacritics)'), findsOneWidget);
    expect(find.text('Shaddah (Gemination)'), findsOneWidget);
  });

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text(appL10n.save));
    await tester.pumpAndSettle();
  }

  testWidgets('Strict is applied on Save, not before', (tester) async {
    final app = AppState.instance;
    await openDialog(tester);
    await tester.tap(find.text(appL10n.strictnessStrict));
    await tester.pumpAndSettle();
    expect(find.text(appL10n.strictnessStrictHint), findsOneWidget);
    expect(app.trackerConfig.matchingStrictness, MatchingStrictness.general);

    await save(tester);
    expect(app.trackerConfig.matchingStrictness, MatchingStrictness.strict);
    expect(app.currentMode, AppMode.tajweed);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(AppState.strictMatchingKey), isTrue);
  });

  testWidgets('Choosing strict alone does not switch tajweed on', (tester) async {
    final app = AppState.instance;
    app.setMode(AppMode.wordChecker);
    await openDialog(tester);
    await tester.tap(find.text(appL10n.strictnessStrict));
    await tester.pumpAndSettle();
    await save(tester);
    expect(app.matchingStrictness, MatchingStrictness.strict);
    expect(app.currentMode, AppMode.wordChecker);

    // The switch brings the rules back that were chosen before.
    await openDialog(tester);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await save(tester);
    expect(app.currentMode, AppMode.tajweed);
    expect(app.tajweedConfig.checkTashkeel, isTrue);
    expect(app.tajweedConfig.checkMadd, isFalse);
    app.dismissBanner();
  });

  testWidgets('A tap on a rule turns tajweed on, Cancel changes nothing', (
    tester,
  ) async {
    final app = AppState.instance;
    app.setMode(AppMode.wordChecker);
    for (final button in [appL10n.cancel, appL10n.save]) {
      await openDialog(tester);
      await tester.tap(find.text('Madd (Elongations)'));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(app.currentMode, AppMode.wordChecker);
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
    }
    expect(app.currentMode, AppMode.tajweed);
    expect(app.tajweedConfig.checkMadd, isTrue);
    app.dismissBanner();
  });

  testWidgets('The teacher comes and goes with tajweed, or by himself', (
    tester,
  ) async {
    final app = AppState.instance;
    addTearDown(() => app.teacherNotifier.value = false);
    app.setMode(AppMode.wordChecker);
    Future<void> tapAndSave(Finder what, {required bool tajweed}) async {
      await openDialog(tester);
      await tester.tap(what);
      await tester.pumpAndSettle();
      await save(tester);
      expect(app.currentMode == AppMode.tajweed, tajweed);
    }

    final onOff = find.byType(Switch);
    await tapAndSave(onOff, tajweed: true);
    expect(app.isTeacherOn, isTrue);
    await tapAndSave(find.text(appL10n.onMistakeGoOn), tajweed: true);
    expect(app.isTeacherOn, isFalse);
    await tapAndSave(onOff, tajweed: false);
    expect(app.isTeacherOn, isFalse);
    await tapAndSave(find.text(appL10n.onMistakeRepeat), tajweed: false);
    expect(app.isTeacherOn, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(AppState.teacherKey), isTrue);
  });
}
