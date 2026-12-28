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
import 'package:the_great_quran/ui/zoom/friend_layer.dart';
import 'package:the_great_quran/ui/zoom/zoom_home_screen.dart';
import 'package:the_great_quran/ui/zoom/zoom_session_sheets.dart';

import 'fakes.dart';

/// The friends page, the button in a meeting, and the call over everything.

final AppState app = AppState.instance;
final MaglisController maglis = MaglisController.instance;
final MaglisFriends friends = MaglisFriends.instance;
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

final ali = MaglisFriend(id: 'a1', name: 'Ali');
final umar = MaglisFriend(id: 'b2', name: 'Abdurrahman ibn Abdullah al-Farsi');

Future<void> openFriends(WidgetTester tester) async {
  await tester.pumpWidget(host(home()));
  await settle(tester);
  await tester.tap(find.text('Friends'));
  await settle(tester);
}

/// As main.dart does it: the layer is above the navigator.
Widget host(Widget child, {double text = 1}) => RepaintBoundary(
  key: shotKey,
  child: MaterialApp(
    key: UniqueKey(),
    debugShowCheckedModeBanner: false,
    locale: app.lang.locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppThemeBuilder.themeFor(app.theme, app.colors, app.isDarkMode),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
      child: Stack(
        fit: StackFit.expand,
        children: [?child, const FriendLayer()],
      ),
    ),
    home: child,
  ),
);

Widget home() => ZoomHomeScreen(onOpenMushaf: () {}, onOpenActiveSession: () {});

Future<void> settle(WidgetTester tester) async {
  for (int i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void sized(WidgetTester tester, [Size size = const Size(360, 740)]) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
}

void meet({int people = 2}) {
  final net = FakeNetwork()
    ..remotePeerIds = ['b']
    ..participantCount = people;
  final session = MaglisActiveSession(
    roomCode: '49882',
    localPeerId: 'a',
    net: net,
    page: 1,
    cursor: (surah: 1, ayah: 1, word: null),
    isHost: true,
  );
  session.peerMetas['b'] = const MaglisPeerMeta(displayName: 'Bilal');
  maglis.showSessionForTesting(session);
}

FriendCall call(FriendCallState state) => FriendCall('c', ali, '49882', state);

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

  setUp(() async {
    SharedPreferences.setMockInitialValues({'qm_display_name': 'Me'});
    app.setLanguage(AppLanguage.en);
    await MeetingStore.instance.load();
  });

  tearDown(() {
    friends.showForTesting();
    maglis.showSessionForTesting(null);
  });

  testWidgets('the page says who is online, and those come first', (
    tester,
  ) async {
    sized(tester);
    await tester.pumpWidget(host(home()));
    await settle(tester);
    await tester.tap(find.text('Friends'));
    await settle(tester);
    expect(find.text(appL10n.friendNone), findsOneWidget);
    await shoot(tester, 'friends_none');

    friends.showForTesting(friends: [ali, umar], online: {umar.id});
    await settle(tester);
    await shoot(tester, 'friends');
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(umar.name)).dy,
      lessThan(tester.getTopLeft(find.text('Ali')).dy),
    );

    friends.showForTesting(friends: [ali, umar], online: {ali.id});
    await settle(tester);
    expect(
      tester.getTopLeft(find.text('Ali')).dy,
      lessThan(tester.getTopLeft(find.text(umar.name)).dy),
    );
  });

  testWidgets('the button does what is possible right now', (tester) async {
    sized(tester);
    await openFriends(tester);
    friends.showForTesting(friends: [ali]);
    await settle(tester);
    expect(find.text('Invite'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);

    friends.showForTesting(friends: [ali], online: {ali.id});
    await settle(tester);
    expect(find.text('Meet'), findsOneWidget);
    await tester.tap(find.text('Ali'));
    await settle(tester);
    expect(maglis.isStarting, isFalse, reason: 'only the button calls');

    friends.showForTesting(
      friends: [ali],
      online: {ali.id},
      inMeeting: {ali.id},
    );
    await settle(tester);
    expect(find.text('In a meeting'), findsOneWidget);
    expect(find.text('Join'), findsOneWidget);
    meet();
    await settle(tester);
    await tester.tap(find.text('Join'));
    await settle(tester);
    expect(find.text(appL10n.meetingAlreadyInOther), findsOneWidget);
    expect(friends.call, isNull);
  });

  testWidgets('nobody is called into a full meeting', (tester) async {
    sized(tester);
    await openFriends(tester);
    meet(people: 4);
    friends.showForTesting(friends: [ali], online: {ali.id});
    await settle(tester);
    await tester.tap(find.text('Meet'));
    await settle(tester);
    expect(find.text(appL10n.meetingFullMax), findsOneWidget);
    expect(friends.call, isNull);
  });

  testWidgets('the menu renames a friend, and gives the name back', (
    tester,
  ) async {
    sized(tester);
    await openFriends(tester);
    final friend = MaglisFriend(
      id: 'c3',
      name: 'Abu Bakr',
      firstName: 'Bilal',
    );
    friends.showForTesting(friends: [friend]);
    await settle(tester);
    await shoot(tester, 'friends_new_name');
    expect(find.text(friend.title), findsOneWidget);
    expect(friend.title, contains('Bilal'));
    expect(find.text('('), findsNothing, reason: 'letters of the new name');
    expect(find.text('Offline'), findsOneWidget);
    for (final (typed, shown) in [
      ('Uncle', 'Uncle'),
      ('', friend.title),
    ]) {
      await tester.tap(find.byTooltip(appL10n.homeMore));
      await settle(tester);
      await shoot(tester, 'friends_menu');
      await tester.tap(find.text('Rename'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), typed);
      await settle(tester);
      await shoot(tester, 'friends_rename');
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(find.text(shown), findsOneWidget);
    }
  });

  testWidgets('whoever wants to join is let in or not', (tester) async {
    sized(tester);
    meet();
    await tester.pumpWidget(host(home()));
    friends.showForTesting(
      friends: [ali],
      call: FriendCall('c', ali, '', FriendCallState.ringingHere),
    );
    await settle(tester);
    await shoot(tester, 'friend_wants_in');
    expect(find.text(appL10n.roomWantsToJoin('Ali')), findsOneWidget);
    await tester.tap(find.byTooltip('Accept'));
    await settle(tester);
    expect(friends.call, isNull);
  });

  testWidgets('a friend is removed only after a question', (tester) async {
    sized(tester);
    friends.showForTesting(friends: [ali]);
    await tester.pumpWidget(host(home()));
    await settle(tester);
    await tester.tap(find.text('Friends'));
    await settle(tester);
    for (final answer in [appL10n.cancel, appL10n.friendRemove]) {
      await tester.tap(find.byTooltip(appL10n.homeMore));
      await settle(tester);
      await tester.tap(find.text(appL10n.friendRemove));
      await settle(tester);
      expect(find.text(appL10n.friendRemoveAsk('Ali')), findsOneWidget);
      expect(friends.friends, hasLength(1));
      await tester.tap(find.text(answer).last);
      await settle(tester);
    }
    expect(friends.friends, isEmpty);
  });

  testWidgets('a call is seen over an open dialog, and can be declined', (
    tester,
  ) async {
    sized(tester);
    await tester.pumpWidget(host(home()));
    await settle(tester);
    unawaited(
      showDialog<void>(
        context: tester.element(find.byType(ZoomHomeScreen)),
        builder: (_) => const AlertDialog(title: Text('Dialog')),
      ),
    );
    await settle(tester);
    friends.showForTesting(
      friends: [ali],
      call: call(FriendCallState.ringingHere),
    );
    await settle(tester);
    await shoot(tester, 'friend_calls');
    expect(find.text(appL10n.friendInvites('Ali')), findsOneWidget);
    expect(find.byTooltip('Accept').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Decline'));
    await settle(tester);
    expect(friends.call, isNull);
    expect(find.text(appL10n.friendInvites('Ali')), findsNothing);
    expect(find.text('Dialog'), findsOneWidget, reason: 'nothing else closed');
  });

  testWidgets('the page beneath can be used while nobody calls', (
    tester,
  ) async {
    sized(tester);
    await tester.pumpWidget(host(home()));
    await settle(tester);
    await tester.tap(find.text(appL10n.meetingNew));
    await settle(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('the meeting has a button for whoever is no friend', (
    tester,
  ) async {
    sized(tester, const Size(320, 640));
    meet();
    await tester.pumpWidget(
      host(const Scaffold(body: ZoomParticipantsSheet()), text: 1.4),
    );
    await settle(tester);
    await shoot(tester, 'friend_add');
    expect(find.byTooltip('Add friend'), findsOneWidget, reason: 'not for us');
    expect(tester.takeException(), isNull);
  });

  testWidgets('every card fits in every language, also with large text', (
    tester,
  ) async {
    sized(tester, const Size(320, 640));
    for (final language in AppLanguage.values) {
      app.setLanguage(language);
      await tester.pumpWidget(host(home(), text: 1.6));
      await settle(tester);
      await tester.tap(find.text(appL10n.homeFriends).last);
      for (final show in [
        () => friends.showForTesting(),
        () => friends.showForTesting(
          friends: [umar, ali],
          online: {umar.id},
          requests: [(peerId: 'b', friend: umar)],
        ),
        for (final state in FriendCallState.values)
          for (final code in ['49882', ''])
            () => friends.showForTesting(
              friends: [ali],
              online: {ali.id},
              inMeeting: {ali.id},
              call: FriendCall('c', umar, code, state),
            ),
      ]) {
        show();
        await settle(tester);
        expect(tester.takeException(), isNull, reason: language.name);
      }
      friends.showForTesting(friends: [ali, umar], online: {ali.id});
      await settle(tester);
      if (language == AppLanguage.ar) await shoot(tester, 'friends_ar');
    }
  });
}
