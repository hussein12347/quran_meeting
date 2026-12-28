import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show DynamicLibrary;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:quran_tarteel/quran_tarteel.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/app/recitation_orchestrator.dart';
import 'package:the_great_quran/core/app_state.dart';
import 'package:the_great_quran/engine/recitation_engine.dart';
import 'package:the_great_quran/l10n/l10n.dart';
import 'package:the_great_quran/maglis/maglis.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/maglis/maglis_packet.dart';
import 'package:the_great_quran/mushaf/mushaf_page.dart';
import 'package:the_great_quran/mushaf/mushaf_view.dart';
import 'package:the_great_quran/ui/design/app_theme.dart';
import 'package:the_great_quran/ui/feature_hints.dart';
import 'package:the_great_quran/ui/onboarding_screen.dart';
import 'package:the_great_quran/ui/tracking_screen.dart';
import 'package:the_great_quran/ui/widgets/app_banner.dart';
import 'package:the_great_quran/ui/widgets/mic_bar.dart';
import 'package:the_great_quran/ui/zoom/meeting_strip.dart';
import 'package:the_great_quran/ui/zoom/person_picture.dart';
import 'package:the_great_quran/ui/zoom/zoom_home_screen.dart';
import 'package:the_great_quran/ui/zoom/zoom_pip_overlay.dart';
import 'package:the_great_quran/ui/zoom/zoom_session_screen.dart';
import 'package:the_great_quran/ui/zoom/zoom_session_sheets.dart';

import 'fakes.dart';

/// The Mushaf during a meeting, in the whole app around a fake engine, a fake
/// microphone and a fake meeting.

final AppState app = AppState.instance;
final MaglisController maglis = MaglisController.instance;
final FeatureHints hints = FeatureHints.instance;
final AppLocalizations en = lookupAppLocalizations(const Locale('en'));
final GlobalKey shotKey = GlobalKey();

const Size phone = Size(412, 915);
const Size smallPhone = Size(360, 640);
const Size lying = Size(915, 412);
const Size tablet = Size(820, 1180);
const double statusBar = 28;

const unsupported = TajweedError(
  TajweedErrorCode.runtimeUnsupported,
  'not on this device',
);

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

/// See orchestrator_test.dart.
void loadPageEngine() {
  if (!Platform.isWindows) return;
  final config =
      jsonDecode(File('.dart_tool/package_config.json').readAsStringSync())
          as Map<String, dynamic>;
  final package = (config['packages'] as List)
      .cast<Map<String, dynamic>>()
      .firstWhere((p) => p['name'] == 'qvp_flutter');
  final root = Directory.fromUri(Uri.parse(package['rootUri'] as String)).path;
  DynamicLibrary.open('$root/windows/qvp_ffi.dll');
}

/// Also shows cameras that are on, and keeps what is sent.
class _Net extends FakeNetwork {
  final List<MaglisPacket> sent = [];
  final MaglisVideo _cameras = _Cameras();
  @override
  MaglisVideo get video => _cameras;
  @override
  bool isPeerConnected(String id) => true;
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName case #sendPacket || #sendFloor) {
      sent.add(invocation.positionalArguments.first as MaglisPacket);
    }
    return super.noSuchMethod(invocation);
  }

  Iterable<MaglisHostAction> get actions =>
      sent.map((p) => p.hostAction).nonNulls;
}

class _Cameras implements MaglisVideo {
  final Map<String, _Renderer> _others = {};
  @override
  RTCVideoRenderer? get localRenderer => null;
  @override
  RTCVideoRenderer? remoteRenderer(String peerId) =>
      _others[peerId] ??= _Renderer();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Renderer extends RTCVideoRenderer {
  @override
  MediaStream? get srcObject => _Stream();
  @override
  bool get renderVideo => false;
}

class _Stream implements MediaStream {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final repository = QuranRepository();

  /// Every engine the app has made, the newest last.
  final engines = <FakeEngine>[];
  late _Net net;
  late MaglisActiveSession session;

  setUpAll(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in [
      'com.llfbandit.app_links/messages',
      'com.llfbandit.app_links/events',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (_) async => null,
      );
    }
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '${Directory.current.path}/build/test_support',
    );
    Future<ByteData> file(String name) async =>
        ByteData.sublistView(File('assets/fonts/$name').readAsBytesSync());
    for (final (family, data) in [
      ('onest', file('Onest-Variable.ttf')),
      ('vazirmatn', file('Vazirmatn-Variable.ttf')),
      ('HafsSmart', file('HafsSmart_08.ttf')),
      ('MaterialIcons', rootBundle.load('fonts/MaterialIcons-Regular.otf')),
    ]) {
      await (FontLoader(family)..addFont(data)).load();
    }
    SharedPreferences.setMockInitialValues({});
    loadPageEngine();
    await MushafProvider.instance.loadData();
    await repository.loadAsset();
    QuranWordId.load(repository);
  });

  Future<void> wait(WidgetTester tester, [int ms = 400]) async {
    for (int i = 0; i < ms; i += 50) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Waits for what takes real time, such as reading a file.
  Future<void> until(WidgetTester tester, bool Function() isDone) async {
    for (int i = 0; i < 100 && !isDone(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(isDone(), isTrue);
  }

  void put(String id, MaglisPeerMeta meta) {
    session.peerMetas[id] = meta;
    if (!net.remotePeerIds.contains(id)) {
      net
        ..remotePeerIds = [...net.remotePeerIds, id]
        ..participantCount = net.remotePeerIds.length + 1;
    }
    maglis.networkChangedForTesting();
  }

  void meet({
    List<String> names = const ['Yusuf', 'Maryam'],
    bool isHost = false,
    bool videoOn = false,
  }) {
    net = _Net()..isMicMuted = false;
    session = MaglisActiveSession(
      roomCode: '49882',
      localPeerId: 'me',
      net: net,
      page: 1,
      cursor: (surah: 1, ayah: 1, word: null),
      isHost: isHost,
    );
    if (!isHost && names.isNotEmpty) session.hostId = names.first.toLowerCase();
    maglis.showSessionForTesting(session);
    for (final (i, name) in names.indexed) {
      put(
        name.toLowerCase(),
        MaglisPeerMeta(
          displayName: name,
          isHost: !isHost && i == 0,
          videoOn: videoOn,
        ),
      );
    }
  }

  void receive(MaglisHostAction action, {String from = 'yusuf'}) =>
      maglis.handlePacketForTesting(
        MaglisPacket(
          type: MaglisPacketType.ext,
          extType: MaglisExtType.hostAction,
          senderId: from,
          hostAction: action,
        ),
      );

  TrackingScreen screen(WidgetTester tester) =>
      tester.widget(find.byType(TrackingScreen, skipOffstage: false));

  BottomActionBar bar(WidgetTester tester) =>
      tester.widget(find.byType(BottomActionBar));

  /// Where the page that is open lies on the screen.
  Rect page(WidgetTester tester) => tester.getRect(
    find.byWidgetPredicate(
      (w) => w is MushafPage && w.number == app.currentMushafPage.value,
    ),
  );

  /// Presses the Mushaf button, in the meeting or on the start page, and waits
  /// for the pages and the engine.
  Future<void> openMushaf(WidgetTester tester, {bool hasEngine = true}) async {
    final room = find.byType(ZoomSessionScreen);
    room.evaluate().isEmpty
        ? tester
              .widget<ZoomHomeScreen>(find.byType(ZoomHomeScreen))
              .onOpenMushaf()
        : tester.widget<ZoomSessionScreen>(room).onOpenMushaf();
    await tester.pump();
    // Also waits for the Quran text: a load that this test leaves unfinished
    // would never finish for the next one.
    await until(
      tester,
      () =>
          MushafProvider.instance.isReady &&
          screen(tester).repository.isLoaded &&
          (!hasEngine || engines.isNotEmpty && engines.last.cacheChecks > 0),
    );
    await wait(tester, 800);
  }

  Finder inStrip(Finder what) =>
      find.descendant(of: find.byType(MeetingStrip), matching: what);

  /// Runs [body] in the app, on its start page or, by default, at its Mushaf.
  void inApp(
    String name,
    Future<void> Function(WidgetTester tester) body, {
    bool isConfigured = true,
    Object? engineError,
    FakeEngine Function()? makeEngine,
    Size size = phone,
    bool atMushaf = true,
    AppLanguage language = AppLanguage.en,
    AppTheme theme = AppTheme.white,
  }) => testWidgets(name, (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.view.padding = tester.view.viewPadding = const FakeViewPadding(
      top: statusBar,
    );
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({OnboardingScreen.doneKey: true});
    RecordPlatform.instance = FakeMicrophone();
    await tester.runAsync(app.load);
    app
      ..setLanguage(language)
      ..setTheme(theme);
    app.currentMushafPage.value = 1;
    await hints.reset();
    engines.clear();
    FakeEngine newEngine() {
      final engine = makeEngine?.call() ?? FakeEngine(initError: engineError);
      engines.add(engine..repository = repository);
      return engine;
    }

    await tester.pumpWidget(
      RepaintBoundary(
        key: shotKey,
        child: ListenableBuilder(
          listenable: app.themeAndLanguageListenable,
          builder: (context, _) => MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: app.lang.locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: AppThemeBuilder.themeFor(
              app.theme,
              app.colors,
              app.isDarkMode,
            ),
            home: RecitationOrchestrator(
              engineFactory: isConfigured ? (_, _) => newEngine() : null,
            ),
          ),
        ),
      ),
    );
    await wait(tester, 800);
    if (atMushaf) await openMushaf(tester, hasEngine: isConfigured);
    try {
      await body(tester);
    } finally {
      app.dismissBanner();
      await tester.pumpWidget(const SizedBox());
      await wait(tester);
      await tester.pump(const Duration(seconds: 20));
      maglis.showSessionForTesting(null);
      app
        ..setLanguage(AppLanguage.en)
        ..setTheme(AppTheme.white);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  Future<void> openRoom(WidgetTester tester) async {
    final home = find.byType(ZoomHomeScreen);
    home.evaluate().isEmpty
        ? tester
              .widget<MeetingOverMushaf>(find.byType(MeetingOverMushaf))
              .onReturn()
        : tester.widget<ZoomHomeScreen>(home).onOpenActiveSession();
    await wait(tester, 600);
    expect(find.byType(ZoomSessionScreen), findsOneWidget);
  }

  group('faces above the page', () {
    test('only where the page keeps room for its lines', () {
      bool fits(Size size, {double top = 28, double bottom = 0}) =>
          MeetingStrip.fits(
            MediaQueryData(
              size: size,
              padding: EdgeInsets.only(top: top, bottom: bottom),
              viewPadding: EdgeInsets.only(top: top, bottom: bottom),
            ),
          );
      expect(fits(phone), isTrue);
      expect(fits(const Size(390, 844), top: 47, bottom: 34), isTrue);
      expect(fits(const Size(360, 800)), isTrue);
      expect(fits(smallPhone), isFalse);
      expect(fits(lying), isFalse);
      expect(fits(tablet), isFalse);
      expect(fits(const Size(1280, 800)), isFalse);
    });

    inApp('the page moves down by the strip, and back', (tester) async {
      final alone = page(tester);
      final state = tester.state(find.byType(MushafView));
      expect(find.byType(MeetingStrip), findsNothing);
      expect(alone.top, statusBar + 4);

      meet();
      await wait(tester);
      final strip = tester.getRect(find.byType(MeetingStrip));
      expect(strip, const Rect.fromLTWH(0, 0, 412, statusBar + 64));
      expect(page(tester).top, strip.bottom + 4);
      expect(page(tester).width, alone.width);
      expect(find.byType(ZoomPipOverlay), findsNothing);
      expect(tester.state(find.byType(MushafView)), same(state));

      maglis.showSessionForTesting(null);
      await wait(tester);
      expect(find.byType(MeetingStrip), findsNothing);
      expect(page(tester), alone);
      expect(tester.state(find.byType(MushafView)), same(state));
    });

    for (final (name, size) in [
      ('a small phone', smallPhone),
      ('a phone that lies', lying),
      ('a tablet', tablet),
    ]) {
      inApp('on $name the picture floats, and the page stays', size: size, (
        tester,
      ) async {
        final alone = page(tester);
        meet();
        await wait(tester);
        expect(find.byType(MeetingStrip), findsNothing);
        expect(find.byType(ZoomPipOverlay), findsOneWidget);
        expect(page(tester), alone);
        await shoot(tester, 'float_${size.width.round()}');
      });
    }

    inApp('a ring for whoever speaks, without building the pictures again', (
      tester,
    ) async {
      meet(videoOn: true);
      await wait(tester);
      expect(inStrip(find.byType(PersonPicture)), findsNWidgets(2));
      double ring(String id) => tester
          .widget<AnimatedOpacity>(
            find.descendant(
              of: find.byWidgetPredicate(
                (w) => w is SpeakingRing && w.person.id == id,
              ),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity;
      expect(ring('yusuf'), 0);

      final rebuilt = <Type>{};
      debugOnRebuildDirtyWidget = (e, _) => rebuilt.add(e.widget.runtimeType);
      maglis.showSpeakersForTesting({'yusuf'}, main: 'yusuf');
      await tester.pump();
      debugOnRebuildDirtyWidget = null;
      expect(ring('yusuf'), 1);
      expect(ring('maryam'), 0);
      expect(rebuilt, isNotEmpty);
      expect(rebuilt, isNot(contains(PersonPicture)));
      expect(rebuilt, isNot(contains(MeetingStrip)));

      // The others send small pictures, as nobody sees more here.
      await wait(tester, 3000);
      expect(session.needs['yusuf']?.camera, MaglisPictureSize.small);
      expect(session.needs['maryam']?.camera, MaglisPictureSize.small);
    });

    inApp('its buttons', (tester) async {
      meet();
      await wait(tester);
      for (final label in [
        en.dockBackToMeeting,
        en.meetingMute,
        en.roomStartVideo,
        en.homeMore,
      ]) {
        final button = find.byWidgetPredicate(
          (w) => w is IconButton && w.tooltip == label,
        );
        expect(
          tester.getSize(inStrip(button)).shortestSide,
          greaterThanOrEqualTo(48),
          reason: label,
        );
      }

      await tester.tap(inStrip(find.byTooltip(en.meetingMute)));
      await wait(tester);
      expect(net.isMicMuted, isTrue);
      expect(screen(tester).isRecording, isFalse);
      await tester.tap(inStrip(find.byTooltip(en.meetingUnmute)));
      await wait(tester);
      expect(net.isMicMuted, isFalse);

      app.currentMushafPage.value = 5;
      await wait(tester);
      await tester.tap(inStrip(find.byTooltip(en.homeMore)));
      await wait(tester);
      await tester.tap(find.text(en.roomSyncPage));
      await wait(tester);
      final action = net.actions.single;
      expect(action.kind, MaglisHostActionKind.syncPage);
      expect(action.page, 5);

      await tester.tap(inStrip(find.byTooltip(en.homeMore)));
      await wait(tester);
      await tester.tap(find.text(en.roomRaiseHand));
      await wait(tester);
      expect(maglis.handRaised, isTrue);

      await tester.tap(inStrip(find.byTooltip(en.dockBackToMeeting)));
      await wait(tester, 600);
      expect(find.byType(ZoomSessionScreen), findsOneWidget);
      expect(find.byType(MeetingStrip), findsNothing);
    });

    inApp(
      'the page can be shared from the floating picture',
      size: smallPhone,
      (tester) async {
        meet();
        await wait(tester);
        await tester.tap(find.byTooltip(en.homeMore));
        await wait(tester);
        await tester.tap(find.text(en.roomSyncPage));
        await wait(tester);
        expect(net.actions.single.kind, MaglisHostActionKind.syncPage);
      },
    );

    inApp('fits every width and language, with large text', (tester) async {
      meet(names: ['Yusuf', 'Maryam', 'Ibrahim', 'Khadija', 'Musa', 'Zaynab']);
      for (final language in AppLanguage.values) {
        app.setLanguage(language);
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        for (final size in const [
          Size(280, 653),
          Size(320, 700),
          smallPhone,
          phone,
          Size(600, 1024),
          Size(900, 700),
        ]) {
          tester.view.physicalSize = size;
          await wait(tester, 100);
          expect(tester.takeException(), isNull, reason: '$language $size');
        }
      }
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
  });

  group('without recognition', () {
    void noHintsAboutReciting() {
      for (final hint in [
        FeatureHint.recite,
        FeatureHint.voiceSearch,
        FeatureHint.tajweed,
        FeatureHint.hideVerses,
      ]) {
        expect(hints.actions, isNot(contains(hint)));
      }
      expect(
        FeatureGuideSheet.sections(appL10n, app.colors).expand((s) => s.$3),
        [FeatureHint.meeting, FeatureHint.invite],
      );
    }

    for (final (name, isConfigured, error) in [
      ('not set up', false, null),
      ('not supported', true, unsupported),
    ]) {
      inApp(
        '$name: the buttons about reciting are not there',
        isConfigured: isConfigured,
        engineError: error,
        (tester) async {
          final dock = find.byType(BottomActionBar);
          Finder inDock(Finder what) =>
              find.descendant(of: dock, matching: what);
          void onlyTheSurahIsLeft() {
            noHintsAboutReciting();
            expect(app.bannerNotifier.value, isNull);
            for (final what in [
              find.byTooltip(appL10n.dockReciteTooltip),
              find.byTooltip(appL10n.dockHideVerses),
              find.byTooltip(appL10n.dockTajweedTooltip),
              find.byIcon(Icons.mic_rounded),
              find.byType(ReciteIcon),
            ]) {
              expect(inDock(what), findsNothing);
            }
            // In one line with the meeting, and wholly on the screen.
            final surah = tester.getRect(
              inDock(find.byTooltip(appL10n.dockSelectSurah)),
            );
            final meeting = tester.getRect(
              inDock(
                find.byTooltip(
                  maglis.inSession
                      ? appL10n.dockBackToMeeting
                      : appL10n.dockMeetingTooltip,
                ),
              ),
            );
            expect(surah.center.dy, moreOrLessEquals(meeting.center.dy));
            expect(surah.left, greaterThan(meeting.right + 40));
            final width = tester.getSize(dock).width;
            expect(surah.right, inInclusiveRange(width - 40, width - 8));
          }

          onlyTheSurahIsLeft();
          await shoot(tester, 'alone_without_${name.replaceAll(' ', '_')}');
          meet();
          await wait(tester);
          onlyTheSurahIsLeft();
          await shoot(tester, 'meeting_without_${name.replaceAll(' ', '_')}');

          // Words that were hidden before could not be shown again.
          app.toggleBlurMode();
          await wait(tester);
          expect(app.isBlurEffective(isRecording: true), isFalse);
          await shoot(tester, 'hidden_without_${name.replaceAll(' ', '_')}');
          app.toggleBlurMode();

          await tester.tap(inDock(find.byTooltip(appL10n.dockSelectSurah)));
          await wait(tester);
          expect(find.byTooltip(appL10n.voiceSearch), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }

    inApp('no hint speaks of it, and the others still come', (tester) async {
      final seen = <FeatureHint>{};
      Future<void> look() async {
        for (int i = 0; i < 12; i++) {
          await wait(tester, 1000);
          final hint = hints.value;
          if (hint == null) continue;
          seen.add(hint);
          unawaited(hints.close(hint));
        }
      }

      await look();
      expect(seen, {FeatureHint.meeting});
      seen.clear();
      meet();
      await look();
      expect(seen, isEmpty);
    }, engineError: unsupported);

    inApp('what others recite still lights up, on its page', (tester) async {
      meet();
      final words = screen(tester).controller;
      maglis.handlePacketForTesting(
        const MaglisPacket(
          type: MaglisPacketType.floorClaim,
          senderId: 'yusuf',
          cursor: (surah: 2, ayah: 6, word: null),
          ts: 1000,
        ),
      );
      await wait(tester, 800);
      expect(maglis.isRemoteReciting, isTrue);
      expect(app.currentMushafPage.value, 3);
      maglis.handlePacketForTesting(
        const MaglisPacket(
          type: MaglisPacketType.recitationUpdate,
          senderId: 'yusuf',
          seq: 1,
          cursor: (surah: 2, ayah: 6, word: 2),
          words: [
            WordJudged(
              surah: 2,
              ayah: 6,
              wordInAyah: 0,
              verdict: WordEvaluationVerdict.correct,
            ),
            WordJudged(
              surah: 2,
              ayah: 6,
              wordInAyah: 1,
              verdict: WordEvaluationVerdict.skipped,
            ),
          ],
        ),
      );
      await wait(tester);
      expect(words.wordVerdict(2, 6, 0), WordEvaluationVerdict.correct);
      expect(words.wordVerdict(2, 6, 1), WordEvaluationVerdict.skipped);
      await shoot(tester, 'meeting_without_others_recite');
    }, engineError: unsupported);
  });

  group('one microphone', () {
    inApp('outside a meeting all is as before', (tester) async {
      expect(bar(tester).reciteKey, ReciteKey.mic);
      final dock = find.byType(BottomActionBar);
      expect(
        find.descendant(of: dock, matching: find.byIcon(Icons.mic_rounded)),
        findsOneWidget,
      );
      expect(find.byType(ReciteIcon), findsNothing);
      expect(
        hints.actions.keys,
        containsAll([FeatureHint.recite, FeatureHint.tajweed]),
      );
      await shoot(tester, 'alone_with');
    });

    inApp('the one that mutes is above, and reciting has its own', (
      tester,
    ) async {
      final before = tester.getRect(find.byType(BottomActionBar));
      final dock = find.byType(BottomActionBar);
      final key = tester.getCenter(
        find.descendant(of: dock, matching: find.byIcon(Icons.mic_rounded)),
      );
      meet();
      await wait(tester);
      expect(tester.getRect(dock), before);
      expect(
        find.descendant(of: dock, matching: find.byIcon(Icons.mic_rounded)),
        findsNothing,
      );
      expect(inStrip(find.byIcon(Icons.mic_rounded)), findsOneWidget);
      final recite = find.byType(ReciteIcon);
      expect(recite, findsOneWidget);
      expect((tester.getCenter(recite) - key).distance, lessThan(16));
      // Its name stays, also once the other names have folded away.
      final labels = DockLabels.instance;
      final bool had = labels.value;
      addTearDown(() => labels.value = had);
      labels.value = false;
      await wait(tester);
      expect(tester.getSize(find.text(en.dockRecite)).height, greaterThan(8));

      await tester.tap(recite);
      await wait(tester);
      expect(screen(tester).isRecording, isTrue);
      expect(net.isMicMuted, isFalse);
      await shoot(tester, 'meeting_with_reciting');
      screen(tester).onToggleRecord();
      await wait(tester);
    });
  });

  group('leaving', () {
    inApp('a guest is asked first', (tester) async {
      meet();
      await wait(tester);
      bar(tester).onMaglisExitTap!();
      await wait(tester, 600);
      expect(find.byType(ZoomEndLeaveSheet), findsOneWidget);
      expect(find.text(en.roomEndForAll), findsNothing);
      await tester.tap(find.text(en.cancel));
      await wait(tester, 600);
      expect(maglis.inSession, isTrue);

      bar(tester).onMaglisExitTap!();
      await wait(tester, 600);
      await tester.tap(find.text(en.dockLeaveMeeting).last);
      await wait(tester, 800);
      expect(maglis.inSession, isFalse);
      expect(find.byType(ZoomEndLeaveSheet), findsNothing);
      expect(find.text(en.meetingYouLeft), findsOneWidget);
      // The Mushaf stays open, with nothing that listens any more.
      expect(find.byType(TrackingScreen), findsOneWidget);
      expect(engines.single.destroyed, isTrue);
    });

    inApp('the host can end it for everyone', (tester) async {
      meet(isHost: true);
      await wait(tester);
      bar(tester).onMaglisExitTap!();
      await wait(tester, 600);
      await tester.tap(find.text(en.roomEndForAll));
      await wait(tester, 800);
      expect(maglis.inSession, isFalse);
      expect(net.actions.single.kind, MaglisHostActionKind.endForAll);
    });
  });

  group('messages', () {
    inApp('on every page, once, and above the buttons', atMushaf: false, (
      tester,
    ) async {
      meet();
      Future<void> isShownOnce(String text) async {
        await wait(tester, 600);
        expect(find.text(text), findsOneWidget);
        expect(find.byType(AppBannerCard), findsOneWidget);
      }

      Rect card() => tester.getRect(find.byType(AppBannerCard));

      // They fire just before the ones with a name, and would say it twice.
      expect((maglis.onPeerJoined, maglis.onPeerLeft), (null, null));
      expect(find.byType(ZoomHomeScreen), findsOneWidget);
      maglis.onPersonJoined!('Aisha');
      await isShownOnce(en.roomJoined('Aisha'));
      expect(card().bottom, lessThanOrEqualTo(phone.height - 58));
      // Nor the way back to the meeting, at the top.
      final back = find.text(en.dockBackToMeeting);
      expect(card().top, greaterThan(tester.getRect(back).bottom));
      expect(back.hitTestable(), findsOneWidget);
      await shoot(tester, 'banner_home');

      await openRoom(tester);
      maglis.onPersonLeft!('Aisha');
      await isShownOnce(en.roomLeft('Aisha'));
      final mute = find.text(en.meetingMute).evaluate().isEmpty
          ? find.byIcon(Icons.mic_rounded).last
          : find.text(en.meetingMute).last;
      expect(card().bottom, lessThan(tester.getRect(mute).top));
      expect(find.text(en.leave).hitTestable(), findsOneWidget);
      await shoot(tester, 'banner_room');

      await openMushaf(tester);
      maglis.onPersonJoined!('');
      await isShownOnce(en.meetingPeerJoined);
      expect(
        card().bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(ReciteIcon)).top),
      );
      await shoot(tester, 'banner_mushaf');
      maglis.onPersonLeft!('');
      await isShownOnce(en.meetingPeerLeft);

      app.dismissBanner();
      await wait(tester, 800);
      expect(find.byType(AppBannerCard), findsNothing);
    });

    inApp('the host muted us, and ended the meeting', (tester) async {
      meet();
      await openRoom(tester);
      receive(const MaglisHostAction(kind: MaglisHostActionKind.muteAll));
      await wait(tester, 600);
      expect(net.isMicMuted, isTrue);
      expect(find.text(en.roomMutedByHost), findsOneWidget);

      // Also with a sheet of the room open, which must not outlive it.
      unawaited(
        ZoomEndLeaveSheet.show(
          tester.element(find.byType(ZoomSessionScreen)),
          onLeave: () {},
        ),
      );
      await wait(tester, 600);
      expect(find.byType(ZoomEndLeaveSheet), findsOneWidget);
      receive(const MaglisHostAction(kind: MaglisHostActionKind.endForAll));
      await wait(tester, 1000);
      expect(maglis.inSession, isFalse);
      expect(find.byType(ZoomEndLeaveSheet), findsNothing);
      expect(find.byType(ZoomHomeScreen), findsOneWidget);
      expect(find.text(en.roomEndedByHost), findsOneWidget);
    });
  });

  group('the page that is open', () {
    inApp('is told once the pages rest, and that it closed at once', (
      tester,
    ) async {
      meet();
      await wait(tester, 250);
      expect(session.mushafPage, isNull);
      await wait(tester, 300);
      expect(session.mushafPage, 1);

      for (int page = 2; page <= 6; page++) {
        app.currentMushafPage.value = page;
        await wait(tester, 200);
        expect(session.mushafPage, 1, reason: 'still turning');
      }
      await wait(tester, 500);
      expect(session.mushafPage, 6);

      tester
          .widget<MeetingOverMushaf>(find.byType(MeetingOverMushaf))
          .onReturn();
      await tester.pump();
      expect(session.mushafPage, isNull);
      app.currentMushafPage.value = 8;
      await wait(tester, 800);
      expect(session.mushafPage, isNull, reason: 'nobody sees it');
    });

    inApp('opens where another has it', (tester) async {
      meet();
      await openRoom(tester);
      ZoomSessionScreen room() => tester.widget(find.byType(ZoomSessionScreen));
      room().onOpenMushafAt!(50);
      await wait(tester, 800);
      expect(app.currentMushafPage.value, 50);
      expect(find.byType(ZoomSessionScreen), findsNothing);
      expect(page(tester).left, 0);

      await openRoom(tester);
      room().onOpenMushafAt!(9999);
      await wait(tester, 800);
      expect(app.currentMushafPage.value, 50);
      expect(find.byType(ZoomSessionScreen), findsNothing);
    });

    inApp('stays for one who recites', (tester) async {
      meet();
      screen(tester).onToggleRecord();
      await wait(tester);
      expect(screen(tester).isRecording, isTrue);
      await openRoom(tester);
      tester
          .widget<ZoomSessionScreen>(find.byType(ZoomSessionScreen))
          .onOpenMushafAt!(50);
      await wait(tester, 800);
      expect(app.currentMushafPage.value, 1);
      expect(find.byType(ZoomSessionScreen), findsNothing);
      screen(tester).onToggleRecord();
      await wait(tester);
    });
  });

  group('the engines', () {
    final pages = MushafProvider.instance;
    final mushaf = find.byType(TrackingScreen, skipOffstage: false);
    final loading = find.text(en.enginePreparing);

    void expectNothingRuns() {
      expect(mushaf, findsNothing);
      expect(pages.isReady, isFalse);
      expect(pages.cachedPages, isEmpty);
      expect(engines.where((e) => !e.destroyed), isEmpty);
    }

    Future<void> leave(WidgetTester tester) async {
      unawaited(maglis.leaveSession());
      await wait(tester, 800);
      expect(maglis.inSession, isFalse);
    }

    inApp('start with the Mushaf button, not with the app or a meeting', (
      tester,
    ) async {
      pages.close();
      await wait(tester, 3000);
      expectNothingRuns();
      meet();
      await openRoom(tester);
      await wait(tester, 3000);
      expectNothingRuns();
      expect(engines, isEmpty);

      await openMushaf(tester);
      expect(engines.single.initCalls, 1);
      expect(engines.single.isInitialized, isTrue);
      expect(bar(tester).reciteKey, ReciteKey.besideMute);
      expect(find.byType(ReciteIcon).hitTestable(), findsOneWidget);
      await tester.tap(find.byType(ReciteIcon));
      await wait(tester);
      expect(screen(tester).isRecording, isTrue);
      screen(tester).onToggleRecord();
      await wait(tester);
    }, atMushaf: false);

    inApp('stay for the whole meeting, and end with it', (tester) async {
      meet();
      await openRoom(tester);
      await openMushaf(tester);
      final view = tester.state(find.byType(MushafView));
      await openRoom(tester);
      expect(engines.single.destroyed, isFalse);
      await openMushaf(tester);
      expect(tester.state(find.byType(MushafView)), same(view));
      expect(engines.single.initCalls, 1);

      await openRoom(tester);
      await leave(tester);
      expect(find.byType(ZoomHomeScreen), findsOneWidget);
      expect(engines, hasLength(1));
      expectNothingRuns();

      // The next meeting starts them again.
      meet();
      await openRoom(tester);
      expectNothingRuns();
      await openMushaf(tester);
      expect(engines, hasLength(2));
      expect(engines.last.isInitialized, isTrue);
      await tester.tap(find.byType(ReciteIcon));
      await wait(tester);
      expect(screen(tester).isRecording, isTrue);

      // Also when it is left from the start page, during a recitation.
      await tester.binding.handlePopRoute();
      await wait(tester, 600);
      await tester.binding.handlePopRoute();
      await wait(tester, 600);
      expect(find.byType(ZoomHomeScreen), findsOneWidget);
      expect(engines.last.destroyed, isFalse);
      await leave(tester);
      expectNothingRuns();
    }, atMushaf: false);

    inApp('a page still being read goes when the Mushaf is closed', (
      tester,
    ) async {
      meet();
      await wait(tester);
      await leave(tester);
      expect(engines.single.destroyed, isTrue);
      expect(find.byType(MushafView), findsOneWidget);
      expect(pages.isReady, isTrue);
      // It can still follow a recitation, with an engine of its own.
      await tester.tap(find.byIcon(Icons.mic_rounded));
      await wait(tester);
      expect(engines, hasLength(2));
      expect(screen(tester).isRecording, isTrue);

      await tester.binding.handlePopRoute();
      await wait(tester, 600);
      expect(find.byType(ZoomHomeScreen), findsOneWidget);
      expectNothingRuns();
    });

    for (final isPressed in [false, true]) {
      final gate = Completer<void>();
      inApp(
        'left while they start${isPressed ? ' for a recitation' : ''}',
        atMushaf: false,
        makeEngine: () => FakeEngine(initGate: engines.isEmpty ? gate : null),
        (tester) async {
          meet();
          await openRoom(tester);
          await openMushaf(tester);
          expect(engines.single.initCalls, 1);
          expect(engines.single.isInitialized, isFalse);
          if (isPressed) {
            await tester.tap(find.byType(ReciteIcon));
            await wait(tester);
            expect(screen(tester).isLoadingEngine, isTrue);
          }
          await openRoom(tester);
          await leave(tester);
          gate.complete();
          await wait(tester);
          expectNothingRuns();
          expect(app.bannerNotifier.value, isNull);

          meet();
          await openRoom(tester);
          await openMushaf(tester);
          expect(engines, hasLength(2));
          expect(engines.last.isInitialized, isTrue);
          expect(loading, findsNothing);
          await tester.tap(find.byType(ReciteIcon));
          await wait(tester);
          expect(screen(tester).isRecording, isTrue);
          screen(tester).onToggleRecord();
          await wait(tester);
        },
      );
    }

    final gate = Completer<void>();
    inApp(
      'say that they get ready, and a press meanwhile records after it',
      makeEngine: () => FakeEngine(initGate: gate),
      (tester) async {
        meet();
        await wait(tester);
        expect(loading, findsOneWidget);
        final recite = find.byType(ReciteIcon);
        expect(recite.hitTestable(), findsOneWidget);
        await shoot(tester, 'preparing');
        await tester.tap(recite);
        await wait(tester);
        expect(loading, findsOneWidget);
        expect(screen(tester).isRecording, isFalse);
        gate.complete();
        await wait(tester);
        expect(loading, findsNothing);
        expect(screen(tester).isRecording, isTrue);
        expect(engines.single.initCalls, 1);
        screen(tester).onToggleRecord();
        await wait(tester);
      },
    );

    inApp(
      'never download a model without a question',
      makeEngine: () => FakeEngine(cached: false),
      (tester) async {
        expect(engines.single.initCalls, 0);
        expect(loading, findsNothing);
        expect(
          find.byIcon(Icons.mic_rounded).hitTestable(),
          findsOneWidget,
        );
      },
    );

    inApp('the Mushaf opens where the meeting is by now', (tester) async {
      pages.close();
      meet();
      await openRoom(tester);
      receive(
        const MaglisHostAction(
          kind: MaglisHostActionKind.syncPage,
          page: 50,
          surah: 3,
          ayah: 1,
        ),
      );
      await wait(tester);
      await openMushaf(tester);
      expect(app.currentMushafPage.value, 50);
      expect(page(tester).left, 0);
      await openRoom(tester);
      await leave(tester);

      meet();
      await openRoom(tester);
      maglis.handlePacketForTesting(
        const MaglisPacket(
          type: MaglisPacketType.floorClaim,
          senderId: 'yusuf',
          cursor: (surah: 2, ayah: 6, word: null),
          ts: 1000,
        ),
      );
      await wait(tester);
      await openMushaf(tester);
      expect(app.currentMushafPage.value, 3);
      expect(page(tester).left, 0);
      expect(screen(tester).controller.recitationCoordinate, (2, 6));
    }, atMushaf: false);
  });

  inApp('Back goes from the Mushaf to the meeting to the start', (
    tester,
  ) async {
    meet();
    await wait(tester);
    await tester.binding.handlePopRoute();
    await wait(tester, 600);
    expect(find.byType(ZoomSessionScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await wait(tester, 600);
    expect(find.byType(ZoomHomeScreen), findsOneWidget);
    expect(maglis.inSession, isTrue);

    // Once more must not close the app, which would end the meeting.
    await tester.binding.handlePopRoute();
    await wait(tester, 600);
    expect(find.byType(ZoomSessionScreen), findsOneWidget);
    expect(maglis.inSession, isTrue);
    tester
        .widget<ZoomSessionScreen>(find.byType(ZoomSessionScreen))
        .onMinimize!();
    await wait(tester, 600);
    expect(find.byType(ZoomHomeScreen), findsOneWidget);
    expect(maglis.inSession, isTrue);

    // Without a meeting it leads from the Mushaf to the start.
    maglis.showSessionForTesting(null);
    await openMushaf(tester);
    await tester.binding.handlePopRoute();
    await wait(tester, 600);
    expect(find.byType(ZoomHomeScreen), findsOneWidget);
  });

  inApp('the question about leaving closes when the meeting is over', (
    tester,
  ) async {
    meet();
    await wait(tester);
    unawaited(
      ZoomEndLeaveSheet.show(
        tester.element(find.byType(TrackingScreen)),
        onLeave: () {},
      ),
    );
    await wait(tester, 600);
    expect(find.byType(ZoomEndLeaveSheet), findsOneWidget);

    // What happens meanwhile is said above the sheet.
    maglis.onMutedByHost!();
    await wait(tester, 600);
    expect(
      find.descendant(
        of: find.byType(BannerAboveSheet),
        matching: find.text(en.roomMutedByHost),
      ),
      findsOneWidget,
    );

    maglis.showSessionForTesting(null);
    await wait(tester, 600);
    expect(find.byType(ZoomEndLeaveSheet), findsNothing);
    expect(find.byType(TrackingScreen), findsOneWidget);
    await wait(tester, 5000);
  });

  // Only to look at.
  for (final (name, size, language, theme) in [
    ('light', phone, AppLanguage.en, AppTheme.white),
    ('dark', phone, AppLanguage.en, AppTheme.black),
    ('arabic', phone, AppLanguage.ar, AppTheme.sepia),
    ('arabic_dark', phone, AppLanguage.ar, AppTheme.black),
    ('small', smallPhone, AppLanguage.en, AppTheme.white),
    ('small_arabic', smallPhone, AppLanguage.ar, AppTheme.black),
    ('lying', lying, AppLanguage.en, AppTheme.white),
    ('tablet', tablet, AppLanguage.en, AppTheme.white),
  ]) {
    if (shots == null) break;
    inApp('look: $name', size: size, language: language, theme: theme, (
      tester,
    ) async {
      app.currentMushafPage.value = 50;
      meet(names: ['Yusuf', 'Maryam', 'Ibrahim']);
      put(
        'maryam',
        const MaglisPeerMeta(displayName: 'Maryam', micMuted: true),
      );
      maglis.showSpeakersForTesting({'yusuf'}, main: 'yusuf');
      await wait(tester, 1500);
      await shoot(tester, 'meeting_with_$name');
      if (size == phone) {
        await tester.tap(
          inStrip(
            find.byTooltip(lookupAppLocalizations(language.locale).homeMore),
          ),
        );
        await wait(tester);
        await shoot(tester, 'menu_$name');
        await tester.binding.handlePopRoute();
        await wait(tester);
      }
    });
  }
}
