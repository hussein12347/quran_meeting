import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_tarteel/quran_tarteel.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/app/recitation_orchestrator.dart';
import 'package:the_great_quran/core/app_state.dart';
import 'package:the_great_quran/core/mistake_log.dart';
import 'package:the_great_quran/l10n/l10n.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/maglis/maglis_packet.dart';
import 'package:the_great_quran/mushaf/mushaf_provider.dart';
import 'package:the_great_quran/ui/onboarding_screen.dart';
import 'package:the_great_quran/ui/tracking_screen.dart';
import 'package:the_great_quran/ui/widgets/dialogs/voice_search_dialog.dart';
import 'package:the_great_quran/ui/widgets/mic_bar.dart';

import 'fakes.dart';

/// The engine of the pages opens its library by name; Windows finds it once it
/// is loaded. Elsewhere QVP_LIB says where it is, as in deploy.yml.
void loadPageEngine() {
  if (!Platform.isWindows) return;
  final config = jsonDecode(
    File('.dart_tool/package_config.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final package = (config['packages'] as List)
      .cast<Map<String, dynamic>>()
      .firstWhere((p) => p['name'] == 'qvp_flutter');
  final root = Directory.fromUri(Uri.parse(package['rootUri'] as String)).path;
  DynamicLibrary.open('$root/windows/qvp_ffi.dll');
}

/// The whole app around a fake engine, a fake microphone and a fake meeting.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final app = AppState.instance;
  final maglis = MaglisController.instance;
  final repository = QuranRepository();
  late FakeMicrophone mic;
  late FakeEngine engine;

  setUpAll(() async {
    for (final name in [
      'com.llfbandit.app_links/messages',
      'com.llfbandit.app_links/events',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            MethodChannel(name),
            (_) async => null,
          );
    }
    // The pages are unpacked once, and kept for the next run.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => '${Directory.current.path}/build/test_support',
        );
    SharedPreferences.setMockInitialValues({});
    loadPageEngine();
    await MushafProvider.instance.loadData();
    await repository.loadAsset();
    QuranWordId.load(repository);
  });

  Future<void> wait(WidgetTester tester, [int ms = 300]) async {
    for (int i = 0; i < ms; i += 50) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  TrackingScreen screen(WidgetTester tester) =>
      tester.widget(find.byType(TrackingScreen));

  void meet() => maglis.showSessionForTesting(MaglisActiveSession(
        roomCode: '12345',
        localPeerId: 'me',
        net: FakeNetwork(),
        page: 1,
        cursor: (surah: 1, ayah: 1, word: null),
      ));

  /// Runs [body] in the app, opened at its Mushaf.
  void inApp(
    String name,
    Future<void> Function(WidgetTester tester) body, {
    TargetPlatform platform = TargetPlatform.windows,
    Object? engineInitError,
  }) => testWidgets(name, (tester) async {
        SharedPreferences.setMockInitialValues({
          OnboardingScreen.doneKey: true,
        });
        mic = RecordPlatform.instance = FakeMicrophone();
        await tester.runAsync(app.load);
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: RecitationOrchestrator(
            engineFactory: (_, _) => engine = FakeEngine(
              initError: engineInitError,
            )..repository = repository,
          ),
        ));
        // The app is ready once the splash screen is gone and the Quran text is
        // read, which takes real time; only then does the engine start.
        for (int i = 0;
            i < 100 &&
                (find
                        .byType(TrackingScreen, skipOffstage: false)
                        .evaluate()
                        .isEmpty ||
                    engine.initCalls == 0);
            i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await wait(tester, 800);
        // The meeting-first app opens onto Zoom Home; enter Mushaf for reader tests.
        final mushafBtn = find.text('Mushaf');
        if (mushafBtn.evaluate().isNotEmpty) {
          await tester.tap(mushafBtn.first);
          await tester.pump();
        }
        await wait(tester);
        try {
          await body(tester);
        } finally {
          app.dismissBanner();
          await tester.pumpWidget(const SizedBox());
          await wait(tester);
          await tester.pump(const Duration(seconds: 20));
          maglis.showSessionForTesting(null);
          MistakeLog.instance.clear();
        }
      }, variant: TargetPlatformVariant.only(platform));

  inApp('a press records, and another one stops', (tester) async {
    screen(tester).onToggleRecord();
    await wait(tester);
    expect(screen(tester).isRecording, isTrue);
    expect(mic.isOpen, isTrue);
    screen(tester).onToggleRecord();
    await wait(tester);
    expect(screen(tester).isRecording, isFalse);
    expect(mic.isOpen, isFalse);
  });

  inApp('reciting in a meeting leaves the microphone as it was', (tester) async {
    // The floor is taken for the chosen ayah, or else once one is recognised.
    screen(tester).controller.selectCoordinate(1, 2);
    for (final bool muted in [true, false]) {
      final net = FakeNetwork()..isMicMuted = muted;
      maglis.showSessionForTesting(MaglisActiveSession(
        roomCode: '12345',
        localPeerId: 'me',
        net: net,
        page: 1,
        cursor: (surah: 1, ayah: 1, word: null),
      ));
      screen(tester).onToggleRecord();
      await wait(tester);
      expect(net.isMicMuted, isFalse);
      screen(tester).onToggleRecord();
      await wait(tester);
      expect(net.isMicMuted, muted);
    }
  });

  inApp('the last word of a surah is judged before the next one', (tester) async {
    final controller = screen(tester).controller;
    controller.selectCoordinate(1, 7);
    screen(tester).onToggleRecord();
    await wait(tester);
    for (int word = 0; word < 9; word++) {
      engine.judge(1, 7, word);
    }
    await wait(tester);
    expect(controller.judgedWords().last.wordInAyah, 8);
    expect(controller.recitationCoordinate, (2, 1));
    expect(engine.target?.surah, 2);
    screen(tester).onToggleRecord();
    await wait(tester);
  });

  inApp('a meeting leaves the mistakes alone', (tester) async {
    meet();
    screen(tester).onToggleRecord();
    await wait(tester);
    engine.misread(1, 2, 1);
    await wait(tester);
    expect(screen(tester).isRecording, isTrue);
    expect(MistakeLog.instance.isEmpty, isTrue);
  });

  inApp('a microphone that does not open gives the floor back', (tester) async {
    meet();
    screen(tester).controller.selectCoordinate(1, 2);
    mic.failure = StateError('in use');
    screen(tester).onToggleRecord();
    await wait(tester);
    expect(screen(tester).isRecording, isFalse);
    expect(maglis.isLocalReciting, isFalse);
    expect(maglis.activeReciterId, isNull);

    mic.failure = null;
    screen(tester).onToggleRecord();
    await wait(tester);
    expect(screen(tester).isRecording, isTrue);
    expect(maglis.isLocalReciting, isTrue);
  });

  inApp('stopped while the microphone opens, it closes again', (tester) async {
    mic.gate = Completer();
    screen(tester).onToggleRecord();
    await wait(tester);
    expect(mic.starts, 1);
    for (int i = 0; i < 2; i++) {
      // The second press must not start a take next to the one that is ending.
      screen(tester).onToggleRecord();
      await wait(tester);
      expect(screen(tester).isRecording, isFalse);
    }
    mic.gate!.complete();
    await wait(tester);
    expect(mic.isOpen, isFalse);
    expect(mic.starts, 1);

    screen(tester).onToggleRecord();
    await wait(tester);
    expect(mic.isOpen, isTrue);
    expect(screen(tester).isRecording, isTrue);
  });

  inApp('a meeting that ends stops the take without a word', (tester) async {
    meet();
    screen(tester).controller.selectCoordinate(1, 2);
    screen(tester).onToggleRecord();
    await wait(tester);
    expect(maglis.isLocalReciting, isTrue);
    unawaited(maglis.leaveSession());
    await wait(tester);
    expect(screen(tester).isRecording, isFalse);
    expect(mic.isOpen, isFalse);
    expect(find.textContaining('Someone else is reciting'), findsNothing);
  });

  for (final isStarting in [false, true]) {
    inApp('Back ends a voice search, ${isStarting ? 'starting' : 'listening'}',
        (tester) async {
      final gate = Completer<void>();
      if (isStarting) engine.searchGate = gate;
      screen(tester).onVoiceSearchToggle();
      await wait(tester, 1000);
      expect(find.byType(VoiceSearchDialog), findsOneWidget);
      expect(mic.isOpen, !isStarting);
      await tester.binding.handlePopRoute();
      await wait(tester);
      gate.complete();
      await wait(tester, 1000);
      expect(find.byType(VoiceSearchDialog), findsNothing);
      expect(screen(tester).isVoiceSearching, isFalse);
      expect(mic.isOpen, isFalse);
      expect(app.bannerNotifier.value?.id, isNot('mic_error'));

      // The microphone button records again.
      tester.widget<BottomActionBar>(find.byType(BottomActionBar)).onMic();
      await wait(tester, 1000);
      expect(screen(tester).isRecording, isTrue);
      expect(mic.isOpen, isTrue);
      screen(tester).onToggleRecord();
      await wait(tester);
    });
  }

  inApp('an engine that fails closes a starting voice search', (tester) async {
    final gate = engine.searchGate = Completer();
    screen(tester).onVoiceSearchToggle();
    await wait(tester);
    expect(screen(tester).isVoiceSearching, isTrue);
    engine.fail(StateError('broken'));
    await wait(tester);
    expect(screen(tester).isVoiceSearching, isFalse);
    gate.complete();
    await wait(tester);
    expect(mic.isOpen, isFalse);
    expect(mic.starts, 0);
  });

  inApp(
      'when primary engine fails to start, Mushaf stays usable without checking',
      engineInitError: StateError('engine unavailable'),
      (tester) async {
    // On the Windows test VM without qvp_ffi.dll, MushafView may show app_files_error,
    // while the engine warm-up failure itself must stay silent.
    expect(app.bannerNotifier.value?.id, anyOf(isNull, 'app_files_error'));
    screen(tester).onToggleRecord();
    await wait(tester);
    expect(screen(tester).isRecording, isFalse);
    expect(mic.isOpen, isFalse);
    expect(app.bannerNotifier.value, isNotNull);
    expect(app.bannerNotifier.value?.id, isNot('app_files_error'));

    // Mushaf navigation/selection continues working normally.
    final controller = screen(tester).controller;
    controller.selectCoordinate(1, 3);
    await wait(tester);
    expect(controller.recitationCoordinate, (1, 3));
  });
}
