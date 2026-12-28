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
import 'package:the_great_quran/maglis/maglis_packet.dart';
import 'package:the_great_quran/ui/design/app_theme.dart';
import 'package:the_great_quran/ui/zoom/room_door.dart';
import 'package:the_great_quran/ui/zoom/zoom_prejoin_sheets.dart';
import 'package:the_great_quran/ui/zoom/zoom_session_sheets.dart';

import 'fakes.dart';

/// What the host and a newcomer see of the door of a meeting.

final AppState app = AppState.instance;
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

Widget host(Widget child) => RepaintBoundary(
  key: shotKey,
  child: MaterialApp(
    key: UniqueKey(),
    debugShowCheckedModeBanner: false,
    theme: AppThemeBuilder.themeFor(app.theme, app.colors, app.isDarkMode),
    home: Directionality(
      textDirection: app.lang.direction,
      child: Scaffold(backgroundColor: Colors.black, body: child),
    ),
  ),
);

Future<void> settle(WidgetTester tester) async {
  for (int i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late FakeNetwork net;
  late MaglisActiveSession session;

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

  void meeting({bool isHost = true}) {
    net = FakeNetwork()
      ..remotePeerIds = ['b']
      ..participantCount = 2;
    session = MaglisActiveSession(
      roomCode: '49882',
      localPeerId: 'a',
      net: net,
      page: 1,
      cursor: (surah: 1, ayah: 1, word: null),
      isHost: isHost,
    );
    session.peerMetas['b'] = MaglisPeerMeta(
      displayName: 'Umar',
      isHost: !isHost,
      gate: const MaglisGate(),
    );
    if (!isHost) session.hostId = 'b';
    maglis.showSessionForTesting(session);
  }

  void knock(String id, String name) {
    session.knocks[id] = (
      name: name,
      isInside: false,
      timer: Timer(Duration.zero, () {})..cancel(),
    );
    maglis.networkChangedForTesting();
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    app.setLanguage(AppLanguage.en);
    meeting();
  });

  tearDown(() {
    maglis
      ..waitAtDoorForTesting(false)
      ..showSessionForTesting(null);
  });

  void sized(WidgetTester tester, [Size size = const Size(360, 740)]) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  testWidgets('the host is asked about one after the other', (tester) async {
    sized(tester);
    await tester.pumpWidget(host(const JoinRequestBar()));
    expect(find.byType(IconButton), findsNothing);

    knock('x', 'Zaid');
    knock('y', '');
    await tester.pump();
    expect(find.text('Zaid wants to join'), findsOneWidget);
    final card = find.ancestor(
      of: find.text('Zaid wants to join'),
      matching: find.byType(Material),
    );
    expect(tester.getSize(card.first).height, lessThan(80));
    await tester.tap(find.text('Let in'));
    await tester.pump();
    expect(session.gate.admitted, contains('x'));

    final guest = appL10n.roomGuest;
    expect(find.text('$guest wants to join'), findsOneWidget);
    await tester.tap(find.byTooltip('Decline'));
    await tester.pump();
    expect(session.gate.admitted, isNot(contains('y')));
    expect(find.byType(IconButton), findsNothing);
    expect(net.asked.where((s) => s == #answerKnock), hasLength(2));
  });

  testWidgets('it fits in every language on a small phone', (tester) async {
    sized(tester, const Size(320, 600));
    knock('x', 'Abdurrahman ibn Abdullah al-Farisi');
    for (final lang in AppLanguage.values) {
      app.setLanguage(lang);
      await tester.pumpWidget(host(const JoinRequestBar()));
      await tester.pump();
      expect(find.text(appL10n.roomLetIn), findsOneWidget, reason: lang.name);
      expect(tester.takeException(), isNull, reason: lang.name);
      await tester.pumpWidget(host(const ZoomParticipantsSheet()));
      await tester.pump();
      expect(find.text(appL10n.roomAskToJoin), findsOneWidget);
      expect(tester.takeException(), isNull, reason: lang.name);
    }
  });

  testWidgets('the host turns asking on and sends somebody out', (
    tester,
  ) async {
    sized(tester);
    await tester.pumpWidget(host(const ZoomParticipantsSheet()));
    await settle(tester);
    await shoot(tester, 'people');
    expect(maglis.asksBeforeJoin, isFalse);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(maglis.asksBeforeJoin, isTrue);

    final more = find.byTooltip('More');
    expect(more, findsOneWidget, reason: 'not for oneself');
    Future<void> remove() async {
      await tester.tap(more);
      await settle(tester);
      await shoot(tester, 'remove_menu');
      await tester.tap(find.text('Remove from meeting'));
      await settle(tester);
    }

    await remove();
    await shoot(tester, 'remove');
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(session.gate.removed, isEmpty);

    await remove();
    await tester.tap(find.text('Remove from meeting').last);
    await settle(tester);
    expect(session.gate.removed, {'b'});
    expect(net.asked, contains(#expel));
  });

  testWidgets('only the host has these', (tester) async {
    sized(tester);
    meeting(isHost: false);
    knock('x', 'Zaid');
    await tester.pumpWidget(
      host(const Stack(children: [ZoomParticipantsSheet(), JoinRequestBar()])),
    );
    await tester.pump();
    expect(find.byType(Switch), findsNothing);
    expect(find.byTooltip('More'), findsNothing);
    expect(find.textContaining('wants to join'), findsNothing);
  });

  testWidgets('a newcomer hears that they wait, and that it was declined', (
    tester,
  ) async {
    sized(tester);
    maglis.showSessionForTesting(null);
    final answer = Completer<MaglisJoinResult>();
    await tester.pumpWidget(
      host(
        ZoomJoinSheet(
          initialCode: '49882',
          initialName: 'Zaid',
          onJoin:
              ({
                required code,
                required displayName,
                required videoOn,
                required startMuted,
              }) => answer.future,
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.text(appL10n.meetingJoin).last);
    await settle(tester);
    expect(find.byType(WaitingAtDoor), findsOneWidget);
    expect(find.textContaining('Waiting for the host'), findsNothing);
    maglis.waitAtDoorForTesting(true);
    await tester.pump();
    expect(find.textContaining('Waiting for the host'), findsOneWidget);
    await shoot(tester, 'waiting');
    maglis.waitAtDoorForTesting(false);
    answer.complete(MaglisJoinResult.denied);
    await settle(tester);
    expect(find.text('You were not let into this meeting.'), findsOneWidget);
  });

  testWidgets('shots', skip: shots == null, (tester) async {
    sized(tester);
    knock('x', 'Zaid');
    for (final lang in [AppLanguage.en, AppLanguage.ar]) {
      app.setLanguage(lang);
      await tester.pumpWidget(host(const JoinRequestBar()));
      await settle(tester);
      await shoot(tester, 'request_${lang.name}');
      await tester.pumpWidget(host(const ZoomParticipantsSheet()));
      await settle(tester);
      await shoot(tester, 'people_${lang.name}');
    }
  });
}
