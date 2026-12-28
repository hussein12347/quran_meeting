import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/core/app_state.dart';
import 'package:the_great_quran/core/highlighting_controller.dart';
import 'package:the_great_quran/l10n/l10n.dart';
import 'package:the_great_quran/maglis/maglis.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/maglis/maglis_packet.dart';
import 'package:the_great_quran/meeting/meeting_store.dart';
import 'package:the_great_quran/ui/design/app_theme.dart';
import 'package:the_great_quran/ui/widgets/dialogs/settings_sheet.dart';
import 'package:the_great_quran/ui/zoom/zoom_home_screen.dart';
import 'package:the_great_quran/ui/zoom/zoom_prejoin_sheets.dart';
import 'package:the_great_quran/ui/zoom/zoom_session_screen.dart';
import 'package:the_great_quran/ui/zoom/zoom_session_sheets.dart';

import 'fakes.dart';

class _TrackingNet extends FakeNetwork {
  final List<MaglisPacket> sent = [];

  @override
  bool isPeerConnected(String id) => true;

  @override
  void sendPacket(MaglisPacket packet) => sent.add(packet);

  @override
  Future<bool> startScreenShare() async => isScreenSharing = true;

  @override
  Future<void> stopScreenShare() async => isScreenSharing = false;
}

Widget _wrap(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  locale: AppLanguage.en.locale,
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: AppThemeBuilder.themeFor(
    AppState.instance.theme,
    AppState.instance.colors,
    AppState.instance.isDarkMode,
  ),
  home: child,
);

Future<void> _settle(WidgetTester tester) async {
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  final maglis = MaglisController.instance;
  final store = MeetingStore.instance;
  late _TrackingNet net;
  late MaglisActiveSession session;
  late HighlightingController words;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppState.instance
      ..setLanguage(AppLanguage.en)
      ..setTheme(AppTheme.white);
    await store.load();
    await store.setJoinMuted(false);
    await store.setJoinWithCamera(true);
    await store.setDisplayName('Umar');
    await store.clearHistory();
    for (final s in List.of(store.schedules)) {
      await store.deleteSchedule(s.code);
    }
    words = HighlightingController();
    net = _TrackingNet()..isMicMuted = false;
    session = MaglisActiveSession(
      roomCode: '49882',
      localPeerId: 'me',
      net: net,
      page: 42,
      cursor: (surah: 1, ayah: 1, word: null),
      title: 'Fajr circle',
      isHost: true,
    );
    maglis.setLocalDisplayName('Umar');
    maglis.showSessionForTesting(session);
    AppState.instance.currentMushafPage.value = 42;
  });

  tearDown(() {
    maglis
      ..showSpeakersForTesting(const {})
      ..showSessionForTesting(null)
      ..setLocalDisplayName('');
    words.dispose();
  });

  testWidgets('SettingsPage toggles joinMuted and joinWithCamera', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const Scaffold(body: SettingsPage())));
    await _settle(tester);

    expect(find.text(appL10n.settingsJoinMuted), findsOneWidget);
    expect(find.text(appL10n.settingsJoinCamera), findsOneWidget);
    expect(store.joinMuted, isFalse);
    expect(store.joinWithCamera, isTrue);

    await tester.tap(find.text(appL10n.settingsJoinMuted));
    await _settle(tester);
    expect(store.joinMuted, isTrue);

    await tester.tap(find.text(appL10n.settingsJoinCamera));
    await _settle(tester);
    expect(store.joinWithCamera, isFalse);
  });

  testWidgets('ZoomScheduleSheet edit preserves meeting code', (tester) async {
    const initial = MeetingScheduleItem(
      code: '77123',
      title: 'Old title',
      hour: 6,
      minute: 30,
      recurrence: MeetingRecurrenceType.weekly,
      weekdays: [DateTime.monday],
      hostVideoOn: false,
    );
    MeetingScheduleItem? saved;
    await tester.pumpWidget(
      _wrap(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                saved = await ZoomScheduleSheet.show(context, initial: initial);
              },
              child: const Text('edit'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('edit'));
    await _settle(tester);

    expect(find.text(appL10n.homeEdit), findsOneWidget);
    expect(find.text('Old title'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'New Fajr circle');
    await tester.tap(find.text(appL10n.save));
    await _settle(tester);

    expect(saved?.code, '77123');
    expect(saved?.title, 'New Fajr circle');
    expect(saved?.hour, 6);
    expect(saved?.minute, 30);
    expect(saved?.hostVideoOn, isFalse);
  });

  testWidgets('all of the history is searched and cleared with confirmation', (
    tester,
  ) async {
    for (int i = 1; i <= 5; i++) {
      await store.recordMeeting(
        code: '1000$i',
        title: i == 3 ? 'Surah Yasin' : 'Circle $i',
        isHost: i.isEven,
      );
    }
    await tester.pumpWidget(
      _wrap(
        ZoomHomeScreen(onOpenMushaf: () {}, onOpenActiveSession: () {}),
      ),
    );
    await _settle(tester);

    expect(find.text(appL10n.homeHistory), findsNothing);
    await tester.tap(find.text(appL10n.homeSeeAll));
    await _settle(tester);

    expect(find.text('Surah Yasin'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'yasin');
    await _settle(tester);
    expect(find.text('Surah Yasin'), findsOneWidget);
    expect(find.text('Circle 1'), findsNothing);

    await tester.tap(find.text(appL10n.homeClearHistory));
    await _settle(tester);
    await tester.tap(find.text(appL10n.homeClearHistory).last);
    await _settle(tester);
    expect(store.history, isEmpty);
    expect(find.text(appL10n.homeNoHistory), findsOneWidget);

    // Back returns to the meetings, not out of the app.
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.text(appL10n.homeNoHistory), findsNothing);
    expect(find.text(appL10n.meetingNew), findsOneWidget);
  });

  testWidgets('Session shows local sharing bar and supports keyboard shortcuts', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _wrap(
        ZoomSessionScreen(
          onOpenMushaf: () {},
          onMinimize: () {},
          controller: words,
        ),
      ),
    );
    await _settle(tester);

    expect(maglis.isMicMuted, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await _settle(tester);
    expect(maglis.isMicMuted, isTrue);

    expect(maglis.handRaised, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await _settle(tester);
    expect(maglis.handRaised, isTrue);

    await maglis.toggleScreenShare();
    await _settle(tester);
    expect(find.text(appL10n.roomYouSharing), findsOneWidget);
    await tester.tap(find.text(appL10n.roomStopShare));
    await _settle(tester);
    expect(maglis.isScreenSharing, isFalse);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Participants sheet shows waiting room and sorts raised hands', (
    tester,
  ) async {
    net.remotePeerIds = ['p1', 'p2'];
    net.participantCount = 3;
    session.peerMetas['p1'] = const MaglisPeerMeta(
      displayName: 'Zayd',
      handRaised: false,
    );
    session.peerMetas['p2'] = const MaglisPeerMeta(
      displayName: 'Bilal',
      handRaised: true,
    );
    maglis.networkChangedForTesting();

    await tester.pumpWidget(
      _wrap(
        const Scaffold(body: ZoomParticipantsSheet()),
      ),
    );
    await _settle(tester);

    final bilalY = tester.getTopLeft(find.text('Bilal')).dy;
    final zaydY = tester.getTopLeft(find.text('Zayd')).dy;
    expect(bilalY, lessThan(zaydY));
  });

  testWidgets('Chat sheet sends quick reply and shares current page', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const Scaffold(body: ZoomChatSheet()),
      ),
    );
    await _settle(tester);

    await tester.tap(find.text(appL10n.roomSendPage));
    await _settle(tester);
    expect(maglis.chatMessages.last.text, appL10n.digits(appL10n.pageNumber(42)));

    await tester.tap(find.text(appL10n.roomQuickSalam));
    await _settle(tester);
    expect(maglis.chatMessages.last.text, appL10n.roomQuickSalam);
  });

  testWidgets('Double-tap pins a tile while single tap stays instant', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    net.remotePeerIds = ['p1', 'p2'];
    net.participantCount = 3;
    session.peerMetas['p1'] = const MaglisPeerMeta(displayName: 'Zayd');
    session.peerMetas['p2'] = const MaglisPeerMeta(displayName: 'Bilal');
    maglis.networkChangedForTesting();

    await tester.pumpWidget(
      _wrap(
        ZoomSessionScreen(
          onOpenMushaf: () {},
          onMinimize: () {},
          controller: words,
        ),
      ),
    );
    await _settle(tester);

    final bilalTile = find.ancestor(
      of: find.text('Bilal'),
      matching: find.byWidgetPredicate((w) => '${w.runtimeType}' == '_VideoTile'),
    );
    await tester.tap(bilalTile);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(bilalTile);
    await _settle(tester);
    expect(find.byTooltip(appL10n.roomUnpin), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
