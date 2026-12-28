import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/core/app_state.dart';
import 'package:the_great_quran/core/highlighting_controller.dart';
import 'package:the_great_quran/l10n/l10n.dart';
import 'package:the_great_quran/maglis/maglis.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/maglis/maglis_packet.dart';
import 'package:the_great_quran/ui/design/app_theme.dart';
import 'package:the_great_quran/ui/zoom/person_picture.dart';
import 'package:the_great_quran/ui/zoom/zoom_palette.dart';
import 'package:the_great_quran/ui/zoom/zoom_session_screen.dart';
import 'package:the_great_quran/ui/zoom/zoom_session_sheets.dart';
import 'package:the_great_quran/ui/zoom/zoom_sheet_chrome.dart' show AlertDot;

import 'fakes.dart';

/// Who is where on the stage of a meeting, and what can be done with them.

final AppState app = AppState.instance;
final MaglisController maglis = MaglisController.instance;
final GlobalKey shotKey = GlobalKey();

const Size phone = Size(390, 844);
const Size smallPhone = Size(360, 640);
const Size wide = Size(1280, 800);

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

Future<void> settle(WidgetTester tester, [int tenths = 8]) async {
  for (int i = 0; i < tenths; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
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
  Future<bool> startScreenShare() async => isScreenSharing = true;
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #sendPacket) {
      sent.add(invocation.positionalArguments.first as MaglisPacket);
    }
    return super.noSuchMethod(invocation);
  }

  Iterable<MaglisHostAction> get actions =>
      sent.map((p) => p.hostAction).nonNulls;
}

class _Cameras implements MaglisVideo {
  final Map<String, _Renderer> _others = {};
  final _Renderer _ours = _Renderer();
  @override
  RTCVideoRenderer? get localRenderer => _ours;
  @override
  RTCVideoRenderer? remoteRenderer(String peerId) =>
      _others[peerId] ??= _Renderer();
  @override
  RTCVideoRenderer? remoteScreenRenderer(String peerId) => _Renderer();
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
  late _Net net;
  late MaglisActiveSession session;
  late HighlightingController words;

  /// What the screen asked the app to open.
  late List<Object> opened;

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

  /// Somebody comes in, or something about them changes.
  void put(String id, MaglisPeerMeta meta) {
    session.peerMetas[id] = meta;
    if (!net.remotePeerIds.contains(id)) {
      net
        ..remotePeerIds = [...net.remotePeerIds, id]
        ..participantCount = net.remotePeerIds.length + 1;
    }
    maglis.networkChangedForTesting();
  }

  void leave(String id) {
    net
      ..remotePeerIds = [...net.remotePeerIds]
      ..remotePeerIds.remove(id)
      ..participantCount = net.remotePeerIds.length + 1;
    maglis.peerLeftForTesting(id);
  }

  void meeting(List<String> names, {bool isHost = true}) {
    net = _Net()..isMicMuted = false;
    session = MaglisActiveSession(
      roomCode: '49882',
      localPeerId: 'me',
      net: net,
      page: 1,
      cursor: (surah: 1, ayah: 1, word: null),
      isHost: isHost,
    );
    maglis.showSessionForTesting(session);
    for (final name in names) {
      put(name.toLowerCase(), MaglisPeerMeta(displayName: name));
    }
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    app.setLanguage(AppLanguage.en);
    maglis.setLocalDisplayName('Maryam');
    words = HighlightingController();
    opened = [];
  });

  tearDown(() {
    maglis
      ..showSpeakersForTesting(const {})
      ..showSessionForTesting(null)
      ..setLocalDisplayName('');
    words.dispose();
  });

  Widget host(Widget home, {double textScale = 1}) => RepaintBoundary(
    key: shotKey,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: app.lang.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: AppThemeBuilder.themeFor(app.theme, app.colors, app.isDarkMode),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: home,
    ),
  );

  Future<void> openRoom(
    WidgetTester tester, {
    Size size = phone,
    bool canMinimize = true,
    bool canOpenAt = true,
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      host(
        ZoomSessionScreen(
          onOpenMushaf: () => opened.add('mushaf'),
          onOpenMushafAt: canOpenAt ? opened.add : null,
          onMinimize: canMinimize ? () => opened.add('home') : null,
          controller: words,
        ),
        textScale: textScale,
      ),
    );
    await settle(tester);
  }

  /// Nothing may run on after a test.
  Future<void> closeRoom(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  Finder named(String type) =>
      find.byWidgetPredicate((w) => '${w.runtimeType}' == type);

  Finder tileOf(String name) => find.ancestor(
    of: find.textContaining(name),
    matching: named('_VideoTile'),
  );
  double areaOf(WidgetTester tester, String name) {
    final size = tester.getSize(tileOf(name));
    return size.width * size.height;
  }

  /// The one of [names] that is by far the largest.
  String largeOf(WidgetTester tester, List<String> names) {
    final byArea = [...names]
      ..sort((a, b) => areaOf(tester, b).compareTo(areaOf(tester, a)));
    expect(
      areaOf(tester, byArea[0]),
      greaterThan(areaOf(tester, byArea[1]) * 2),
    );
    return byArea[0];
  }

  Future<void> hold(WidgetTester tester, String name) async {
    await tester.longPress(tileOf(name));
    await settle(tester);
  }

  Future<void> press(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await settle(tester);
  }

  Future<void> changeView(WidgetTester tester, String to) async {
    await press(tester, find.text('More'));
    await press(tester, find.text(to));
  }

  /// On a phone the list of people is under More.
  Future<void> openPeople(WidgetTester tester) async {
    if (find.text(appL10n.roomPeople).evaluate().isEmpty) {
      await press(tester, find.text(appL10n.homeMore));
    }
    await tester.ensureVisible(find.text(appL10n.roomPeople).last);
    await press(tester, find.text(appL10n.roomPeople).last);
  }

  Color edgeOf(WidgetTester tester, String name) {
    final edge = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.descendant(of: tileOf(name), matching: named('_TileEdge')),
        matching: find.byType(AnimatedContainer),
      ),
    );
    return ((edge.decoration! as BoxDecoration).border! as Border).top.color;
  }

  group('speaking', () {
    testWidgets('has a green ring, and no picture is built again for it', (
      tester,
    ) async {
      meeting(['Yusuf', 'Umar']);
      put('yusuf', const MaglisPeerMeta(displayName: 'Yusuf', videoOn: true));
      await openRoom(tester);
      for (final name in ['Maryam', 'Yusuf', 'Umar']) {
        expect(edgeOf(tester, name), ZoomPalette.tileBorder);
      }

      final rebuilt = <String>{};
      debugOnRebuildDirtyWidget = (element, _) =>
          rebuilt.add('${element.widget.runtimeType}');
      try {
        maglis.showSpeakersForTesting({'yusuf', 'me'}, main: 'yusuf');
        await tester.pump();
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(edgeOf(tester, 'Yusuf'), ZoomPalette.speakingGreen);
      expect(edgeOf(tester, 'Maryam'), ZoomPalette.speakingGreen);
      expect(edgeOf(tester, 'Umar'), ZoomPalette.tileBorder);
      expect(rebuilt, contains('_TileEdge'));
      expect(rebuilt, isNot(contains('_VideoTile')));
      expect(rebuilt, isNot(contains('PersonPicture')));

      maglis.showSpeakersForTesting({'umar'}, main: 'umar');
      await tester.pump();
      expect(edgeOf(tester, 'Yusuf'), ZoomPalette.tileBorder);
      expect(edgeOf(tester, 'Umar'), ZoomPalette.speakingGreen);
      await closeRoom(tester);
    });

    testWidgets('who recites keeps their own mark', (tester) async {
      meeting(['Yusuf', 'Umar']);
      session.activeReciterId = 'yusuf';
      maglis.showSpeakersForTesting({'umar'}, main: 'umar');
      await openRoom(tester);
      final mark = find.byIcon(Icons.graphic_eq_rounded);
      expect(mark, findsOneWidget);
      expect(
        find.descendant(of: tileOf('Yusuf'), matching: mark),
        findsOneWidget,
      );
      expect(edgeOf(tester, 'Yusuf'), ZoomPalette.speakingGreen);
      await closeRoom(tester);
    });
  });

  testWidgets('large is the pinned one, the reciter, who spoke, the first', (
    tester,
  ) async {
    const people = ['Maryam', 'Yusuf', 'Umar', 'Zaid'];
    meeting(people.sublist(1));
    await openRoom(tester);
    await changeView(tester, 'Speaker view');
    expect(largeOf(tester, people), 'Yusuf');

    maglis.showSpeakersForTesting({'umar'}, main: 'umar');
    await settle(tester);
    expect(largeOf(tester, people), 'Umar');

    session.activeReciterId = 'zaid';
    maglis.networkChangedForTesting();
    await settle(tester);
    expect(largeOf(tester, people), 'Zaid');

    await hold(tester, 'Yusuf');
    await press(tester, find.text('Pin'));
    expect(largeOf(tester, people), 'Yusuf');

    await press(tester, find.byTooltip('Unpin'));
    expect(largeOf(tester, people), 'Zaid');

    // Our own reciting is not for us to look at.
    session.activeReciterId = 'me';
    maglis.networkChangedForTesting();
    await settle(tester);
    expect(largeOf(tester, people), 'Umar');

    // Whoever spoke last and left leaves the place to the first.
    leave('umar');
    await settle(tester);
    expect(largeOf(tester, ['Maryam', 'Yusuf', 'Zaid']), 'Yusuf');
    expect(tester.takeException(), isNull);
    await closeRoom(tester);
  });

  group('two people', () {
    testWidgets('on a phone the other one fills the stage', (tester) async {
      meeting(['Yusuf']);
      await openRoom(tester);
      final large = tester.getRect(tileOf('Yusuf'));
      final ours = tester.getRect(tileOf('Maryam'));
      expect(large.width, greaterThan(370));
      expect(ours.width, lessThan(130));
      expect(large.intersect(ours), ours, reason: 'above the large one');
      expect(ours.center.dx, greaterThan(large.center.dx));

      await changeView(tester, 'Gallery view');
      expect(areaOf(tester, 'Yusuf'), areaOf(tester, 'Maryam'));
      await changeView(tester, 'Speaker view');
      expect(tester.getRect(tileOf('Maryam')), ours);

      // With a third one everybody is equal, unless we chose otherwise.
      await closeRoom(tester);
      maglis.showSessionForTesting(null);
      meeting(['Yusuf']);
      await openRoom(tester);
      put('umar', const MaglisPeerMeta(displayName: 'Umar'));
      await settle(tester);
      expect(
        areaOf(tester, 'Yusuf'),
        moreOrLessEquals(areaOf(tester, 'Maryam'), epsilon: 1),
      );
      await closeRoom(tester);
    });

    for (final lang in [AppLanguage.en, AppLanguage.ar]) {
      testWidgets('ours moves to any corner, clear of the bars, ${lang.name}', (
        tester,
      ) async {
        app.setLanguage(lang);
        meeting(['Yusuf']);
        put('yusuf', const MaglisPeerMeta(displayName: 'Yusuf', mushafPage: 3));
        await openRoom(tester);
        final large = tester.getRect(tileOf('Yusuf'));
        Rect ours() => tester.getRect(tileOf('Maryam'));
        final bool isRtl = lang == AppLanguage.ar;
        expect(ours().center.dx < large.center.dx, isRtl);

        for (final (x, y) in const [(-1, 1), (1, 1), (1, -1), (-1, -1)]) {
          // Far beyond the edge, over the bars.
          await tester.timedDrag(
            tileOf('Maryam'),
            Offset(x * 900, y * 900),
            const Duration(milliseconds: 300),
          );
          await settle(tester);
          expect(ours().center.dx > large.center.dx, x > 0);
          expect(ours().center.dy > large.center.dy, y > 0);
          expect(large.intersect(ours()), ours());
        }

        // It is still there after a look into the Mushaf.
        final before = ours();
        await closeRoom(tester);
        await openRoom(tester);
        expect(ours(), before);
        await closeRoom(tester);
      });
    }

    testWidgets('side by side where there is room', (tester) async {
      meeting(['Yusuf']);
      for (final size in const [Size(768, 1024), wide, Size(844, 390)]) {
        await openRoom(tester, size: size);
        final other = tester.getRect(tileOf('Yusuf'));
        final ours = tester.getRect(tileOf('Maryam'));
        expect(other.size, ours.size, reason: '$size');
        expect(other.top, ours.top, reason: '$size');
        expect(find.byTooltip('Speaker view'), findsOneWidget);
        await closeRoom(tester);
      }
    });
  });

  testWidgets('a video outlives every change of the layout, and the others '
      'hear how large it is', (tester) async {
    meeting(['Yusuf', 'Umar']);
    maglis.followsScreen = true;
    addTearDown(() => maglis.followsScreen = false);
    for (final name in ['Yusuf', 'Umar']) {
      put(name.toLowerCase(), MaglisPeerMeta(displayName: name, videoOn: true));
    }
    MaglisPictureSize sentBy(String id) =>
        (session.needs[id] ?? MaglisPeerMeta.everything).camera;
    State pictureOf(String name) => tester.state(
      find.descendant(of: tileOf(name), matching: find.byType(PersonPicture)),
    );
    await openRoom(tester);
    await tester.pump(const Duration(seconds: 2));
    final yusuf = pictureOf('Yusuf');
    final umar = pictureOf('Umar');
    void expectSame() {
      expect(pictureOf('Yusuf'), same(yusuf));
      expect(pictureOf('Umar'), same(umar));
    }

    await changeView(tester, 'Speaker view');
    await tester.pump(const Duration(seconds: 2));
    expectSame();
    expect(sentBy('yusuf'), MaglisPictureSize.full);
    expect(sentBy('umar'), MaglisPictureSize.small);

    maglis.showSpeakersForTesting({'umar'}, main: 'umar');
    await settle(tester);
    await tester.pump(const Duration(seconds: 2));
    expectSame();
    expect(sentBy('yusuf'), MaglisPictureSize.small);
    expect(sentBy('umar'), MaglisPictureSize.full);

    await hold(tester, 'Yusuf');
    await press(tester, find.text('Pin'));
    expectSame();
    expect(sentBy('yusuf'), MaglisPictureSize.full);
    await press(tester, find.byTooltip('Unpin'));
    await changeView(tester, 'Gallery view');
    expectSame();

    leave('umar');
    await settle(tester);
    expect(pictureOf('Yusuf'), same(yusuf));
    expect(tester.takeException(), isNull);
    await closeRoom(tester);
  });

  testWidgets('a shared screen stays large, with the pinned one first', (
    tester,
  ) async {
    meeting(['Yusuf', 'Umar']);
    await openRoom(tester);
    await hold(tester, 'Umar');
    await press(tester, find.text('Pin'));
    put(
      'yusuf',
      const MaglisPeerMeta(displayName: 'Yusuf', screenSharing: true),
    );
    await settle(tester);
    final screen = tester.getRect(named('_SharedScreen'));
    final umar = tester.getRect(tileOf('Umar'));
    expect(screen.height, greaterThan(umar.height * 4));
    expect(umar.top, greaterThanOrEqualTo(screen.bottom));
    expect(umar.left, lessThan(tester.getRect(tileOf('Maryam')).left));
    await press(tester, find.text('More'));
    expect(find.text('Gallery view'), findsNothing);
    expect(tester.takeException(), isNull);
    await closeRoom(tester);
  });

  group('pin', () {
    testWidgets('is ours alone, and ends when they leave', (tester) async {
      const people = ['Maryam', 'Yusuf', 'Umar'];
      meeting(people.sublist(1), isHost: false);
      await openRoom(tester);
      await hold(tester, 'Umar');
      expect(find.text('Mute'), findsOneWidget, reason: 'only our own');
      expect(find.text('Remove from meeting'), findsNothing);
      await press(tester, find.text('Pin'));
      expect(largeOf(tester, people), 'Umar');
      expect(net.actions, isEmpty);

      // Still pinned after a look into the Mushaf, and in the gallery.
      await closeRoom(tester);
      await openRoom(tester);
      expect(largeOf(tester, people), 'Umar');
      await changeView(tester, 'Gallery view');
      expect(
        find.descendant(of: tileOf('Umar'), matching: find.byTooltip('Unpin')),
        findsOneWidget,
      );
      await changeView(tester, 'Speaker view');

      await hold(tester, 'Umar');
      expect(find.text('Pin'), findsNothing);
      expect(find.text('Unpin'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);

      leave('umar');
      await settle(tester);
      expect(find.byTooltip('Unpin'), findsNothing);
      put('umar', const MaglisPeerMeta(displayName: 'Umar'));
      await settle(tester);
      expect(find.byTooltip('Unpin'), findsNothing);
      expect(
        areaOf(tester, 'Umar'),
        lessThan(areaOf(tester, 'Yusuf') * 1.5),
        reason: 'back to the view from before',
      );
      await closeRoom(tester);
    });

    testWidgets('ends with the meeting', (tester) async {
      meeting(['Yusuf', 'Umar']);
      await openRoom(tester);
      await hold(tester, 'Umar');
      await press(tester, find.text('Pin'));
      await closeRoom(tester);
      maglis.showSessionForTesting(null);
      meeting(['Yusuf', 'Umar']);
      await openRoom(tester);
      expect(find.byTooltip('Unpin'), findsNothing);
      await closeRoom(tester);
    });

    testWidgets('somebody who left while the menu was open is not pinned', (
      tester,
    ) async {
      meeting(['Yusuf', 'Umar']);
      await openRoom(tester);
      await hold(tester, 'Umar');
      leave('umar');
      await tester.pump();
      await press(tester, find.text('Pin'));
      expect(find.byTooltip('Unpin'), findsNothing);
      expect(tester.takeException(), isNull);
      await closeRoom(tester);
    });

    testWidgets('the host can also mute and remove', (tester) async {
      meeting(['Yusuf', 'Umar']);
      await openRoom(tester);
      final menu = find.byWidgetPredicate((w) => w is PopupMenuItem);
      Finder inMenu(String text) =>
          find.descendant(of: menu, matching: find.text(text));

      await hold(tester, 'Yusuf');
      await press(tester, inMenu('Mute'));
      expect(net.actions.single.kind, MaglisHostActionKind.muteOne);
      expect(net.actions.single.target, 'yusuf');

      await hold(tester, 'Yusuf');
      await press(tester, inMenu('Remove from meeting'));
      expect(find.textContaining('Remove Yusuf'), findsOneWidget);
      await press(tester, find.text('Cancel'));
      expect(session.gate.removed, isEmpty);

      // Not twice, and not ourselves.
      put('yusuf', const MaglisPeerMeta(displayName: 'Yusuf', micMuted: true));
      await settle(tester);
      await hold(tester, 'Yusuf');
      expect(inMenu('Mute'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);
      await hold(tester, 'Maryam');
      expect(inMenu('Pin'), findsOneWidget);
      expect(inMenu('Mute'), findsNothing);
      expect(inMenu('Remove from meeting'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);
      await closeRoom(tester);
    });

    testWidgets('a tap still hides the bars at once', (tester) async {
      meeting(['Yusuf']);
      await openRoom(tester);
      CrossFadeState bars() => tester
          .widget<AnimatedCrossFade>(find.byType(AnimatedCrossFade).first)
          .crossFadeState;
      for (final name in ['Yusuf', 'Maryam']) {
        final before = bars();
        await tester.tap(tileOf(name));
        await tester.pump();
        expect(bars(), isNot(before), reason: name);
        await settle(tester);
      }
      await closeRoom(tester);
    });
  });

  group('more', () {
    testWidgets('has everything it had', (tester) async {
      meeting(['Yusuf']);
      net.isScreenShareSupported = true;
      await openRoom(tester);
      await press(tester, find.text('More'));
      for (final reaction in ZoomMoreSheet.reactions) {
        expect(find.text(reaction), findsOneWidget);
      }
      for (final text in [
        'Raise hand',
        'Share screen',
        'Bring everyone to my page',
        'Send invite',
        'Gallery view',
      ]) {
        expect(find.text(text), findsOneWidget);
      }
      // The reactions, the hand, and then everything else.
      final hand = tester.getRect(find.text('Raise hand'));
      expect(hand.top, greaterThan(tester.getRect(find.text('👍')).bottom));
      expect(
        hand.bottom,
        lessThan(tester.getRect(find.text('Send invite')).top),
      );
      expect(find.text('People'), findsOneWidget);

      await press(tester, find.text('Raise hand'));
      expect(maglis.handRaised, isTrue);
      expect(find.byType(ZoomMoreSheet), findsNothing);
      await press(tester, find.text('More'));
      await press(tester, find.text('Lower hand'));
      expect(maglis.handRaised, isFalse);

      await press(tester, find.text('More'));
      await press(tester, find.text('👍'));
      expect(maglis.chatMessages.single.text, '👍');

      await press(tester, find.text('More'));
      await press(tester, find.text('Bring everyone to my page'));
      expect(net.actions.single.kind, MaglisHostActionKind.syncPage);

      await press(tester, find.text('More'));
      await press(tester, find.text('Share screen'));
      expect(maglis.isScreenSharing, isTrue);
      await closeRoom(tester);
    });
  });

  testWidgets('the bar below has the six buttons of a phone, in this order', (
    tester,
  ) async {
    meeting(['Yusuf']);
    for (final (isHost, last) in [(true, 'End'), (false, 'Leave')]) {
      maglis.showSessionForTesting(null);
      meeting(['Yusuf'], isHost: isHost);
      await openRoom(tester, size: smallPhone);
      final places = [
        for (final label in ['Mute', 'Video', 'Mushaf', 'Chat', 'More', last])
          tester.getCenter(find.text(label)),
      ];
      expect(places.map((p) => p.dy).toSet(), hasLength(1));
      expect(
        [for (final p in places) p.dx],
        [for (final p in places) p.dx]..sort(),
      );
      await press(tester, find.text(last));
      expect(find.byType(ZoomEndLeaveSheet), findsOneWidget);
      expect(
        find.text('End meeting for all'),
        isHost ? findsOneWidget : findsNothing,
      );
      await closeRoom(tester);
    }
  });

  testWidgets('a raised hand is marked on More, and on People in there', (
    tester,
  ) async {
    meeting(['Yusuf']);
    await openRoom(tester);
    expect(find.byType(AlertDot), findsNothing);
    put('yusuf', const MaglisPeerMeta(displayName: 'Yusuf', handRaised: true));
    await settle(tester);
    expect(find.byType(AlertDot), findsOneWidget);
    await press(tester, find.text('More'));
    expect(find.byType(AlertDot), findsNWidgets(2));
    await closeRoom(tester);
  });

  group('alone', () {
    final friends = MaglisFriends.instance;
    tearDown(friends.showForTesting);

    void three({FriendCall? call}) => friends.showForTesting(
      friends: [
        MaglisFriend(id: 'a1', name: 'Ali'),
        MaglisFriend(id: 'b2', name: 'Bilal'),
        MaglisFriend(id: 'c3', name: 'Zaynab'),
      ],
      online: {'a1', 'b2'},
      inMeeting: {'b2'},
      call: call,
    );

    testWidgets('it offers whom we can call now, and the link', (tester) async {
      three();
      meeting([]);
      await openRoom(tester);
      expect(find.text("You're the only one here"), findsOneWidget);
      expect(find.text('Ali'), findsOneWidget);
      expect(find.text('Bilal'), findsNothing, reason: 'in another meeting');
      expect(find.text('Zaynab'), findsNothing, reason: 'away');
      expect(find.text('Ring'), findsOneWidget);
      expect(find.textContaining('49882'), findsOneWidget);
      expect(find.text('Invite'), findsOneWidget);

      ZoomSolidButton ring() => tester.widget(
        find.ancestor(
          of: find.text('Ring'),
          matching: find.byType(ZoomSolidButton),
        ),
      );
      expect(ring().onPressed, isNotNull);
      three(
        call: FriendCall(
          'x',
          friends.friends.first,
          '49882',
          FriendCallState.ringingThere,
        ),
      );
      await settle(tester);
      expect(ring().onPressed, isNull, reason: 'one call at a time');
      await closeRoom(tester);
    });

    testWidgets('closed, it stays closed in this meeting', (tester) async {
      three();
      meeting([]);
      await openRoom(tester);
      final before = areaOf(tester, 'Maryam');
      await press(tester, find.byTooltip('Close'));
      expect(find.text('Ring'), findsNothing);
      expect(areaOf(tester, 'Maryam'), greaterThan(before));
      // Also after a look into the Mushaf.
      await closeRoom(tester);
      await openRoom(tester);
      expect(find.text('Ring'), findsNothing);
      await closeRoom(tester);

      maglis.showSessionForTesting(null);
      meeting([]);
      await openRoom(tester);
      expect(find.text('Ring'), findsOneWidget);
      put('yusuf', const MaglisPeerMeta(displayName: 'Yusuf'));
      await settle(tester);
      expect(find.text('Ring'), findsNothing, reason: 'somebody came');
      await closeRoom(tester);
    });

    testWidgets('it fits in every language, also with large text', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      three();
      meeting([]);
      for (final size in const [Size(320, 568), Size(640, 360), phone, wide]) {
        for (final lang in AppLanguage.values) {
          for (final textScale in [1.0, 2.0]) {
            app.setLanguage(lang);
            await openRoom(tester, size: size, textScale: textScale);
            final reason = '${lang.name} $size $textScale';
            expect(tester.takeException(), isNull, reason: reason);
            final me = tester.getRect(tileOf('Maryam'));
            final panel = tester.getRect(find.byType(MeetingLinkField));
            expect(me.overlaps(panel), isFalse, reason: reason);
            expect(me.shortestSide, greaterThan(100), reason: reason);
            if (lang.name == 'en' || lang.name == 'ar') {
              await shoot(
                tester,
                'alone_${size.width.toInt()}_${lang.name}_$textScale',
              );
              await expectLater(
                tester,
                meetsGuideline(labeledTapTargetGuideline),
              );
            }
          }
        }
      }
      await closeRoom(tester);
      semantics.dispose();
    });
  });

  testWidgets('the host mutes one person in the list', (tester) async {
    meeting(['Yusuf', 'Umar']);
    put('umar', const MaglisPeerMeta(displayName: 'Umar', micMuted: true));
    await openRoom(tester);
    await openPeople(tester);
    final mute = find.byTooltip('Mute');
    expect(mute, findsOneWidget, reason: 'not Umar, who is, and not us');
    expect(
      find.descendant(
        of: find.byType(ZoomParticipantsSheet),
        matching: find.byTooltip('More'),
      ),
      findsNWidgets(2),
    );
    await press(tester, mute);
    expect(net.actions.single.kind, MaglisHostActionKind.muteOne);
    expect(net.actions.single.target, 'yusuf');
    await shoot(tester, 'people');
    await closeRoom(tester);

    maglis.showSessionForTesting(null);
    meeting(['Yusuf', 'Umar'], isHost: false);
    await openRoom(tester);
    await openPeople(tester);
    expect(find.byTooltip('Mute'), findsNothing);
    await closeRoom(tester);
  });

  group('the Mushaf of somebody else', () {
    void reads(String name, int? page) => put(
      name.toLowerCase(),
      MaglisPeerMeta(displayName: name, mushafPage: page),
    );
    final bar = find.textContaining('opened the Mushaf');

    testWidgets('can be opened at the same page', (tester) async {
      meeting(['Yusuf']);
      await openRoom(tester);
      expect(bar, findsNothing);
      reads('Yusuf', 5);
      await settle(tester);
      expect(find.text('Yusuf opened the Mushaf'), findsOneWidget);
      reads('Yusuf', 7);
      await settle(tester);
      await press(tester, find.text('Open'));
      expect(opened, [7]);

      await openRoom(tester, canOpenAt: false);
      await press(tester, find.text('Open'));
      expect(opened, [7, 'mushaf']);

      reads('Yusuf', null);
      await settle(tester);
      expect(bar, findsNothing);
      // Our own is no news to us.
      maglis.setMushafPage(4);
      await settle(tester);
      expect(bar, findsNothing);
      await closeRoom(tester);
    });

    testWidgets('closed, it stays closed until they open it anew', (
      tester,
    ) async {
      meeting(['Yusuf', 'Umar']);
      reads('Yusuf', 5);
      reads('Umar', 9);
      await openRoom(tester);
      expect(bar, findsOneWidget, reason: 'one at a time');
      await press(tester, find.byTooltip('Close'));
      expect(bar, findsNothing);
      reads('Yusuf', 6);
      await settle(tester);
      expect(bar, findsNothing, reason: 'they only turned the page');

      // While we are in the Mushaf ourselves, this screen is gone.
      await closeRoom(tester);
      await openRoom(tester);
      expect(bar, findsNothing);
      await closeRoom(tester);
      reads('Yusuf', null);
      reads('Yusuf', 6);
      await openRoom(tester);
      expect(find.text('Yusuf opened the Mushaf'), findsOneWidget);
      await closeRoom(tester);
    });

    testWidgets('names the one who recites first', (tester) async {
      meeting(['Yusuf', 'Umar']);
      reads('Yusuf', 5);
      reads('Umar', 9);
      session.activeReciterId = 'umar';
      await openRoom(tester);
      expect(find.text('Umar opened the Mushaf'), findsOneWidget);
      await closeRoom(tester);
    });

    testWidgets('covers neither a message nor the buttons', (tester) async {
      meeting(['Yusuf']);
      reads('Yusuf', 5);
      await openRoom(tester, size: smallPhone);
      maglis.handlePacketForTesting(
        const MaglisPacket(
          type: MaglisPacketType.ext,
          senderId: 'yusuf',
          ts: 5,
          extType: MaglisExtType.chat,
          chat: MaglisChatMessage(
            id: 'yusuf_5',
            senderId: 'yusuf',
            senderName: 'Yusuf',
            text: 'salam',
            ts: 5,
          ),
        ),
      );
      await settle(tester);
      final rect = tester.getRect(named('_MushafBar'));
      expect(rect.height, moreOrLessEquals(48));
      expect(rect.overlaps(tester.getRect(find.text('salam'))), isFalse);
      expect(rect.overlaps(tester.getRect(named('_ZoomToolbar'))), isFalse);
      expect(rect.overlaps(tester.getRect(named('_ZoomTopBar'))), isFalse);
      expect(rect.overlaps(tester.getRect(tileOf('Maryam'))), isFalse);
      await closeRoom(tester);
    });
  });

  testWidgets('the code reads from left to right in Arabic, too', (
    tester,
  ) async {
    app.setLanguage(AppLanguage.ar);
    meeting(['Yusuf']);
    await openRoom(tester);

    /// Where each digit of 49 882 is drawn, and whatever comes after them.
    void expectInOrder(Finder shown) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: shown, matching: find.byType(RichText)),
      );
      final text = paragraph.text.toPlainText();
      final first = text.indexOf(appL10n.digits(4));
      final places = [
        for (final i in [0, 1, 3, 4, 5])
          paragraph
              .getBoxesForSelection(
                TextSelection(
                  baseOffset: first + i,
                  extentOffset: first + i + 1,
                ),
              )
              .single
              .left,
      ];
      expect(places, [...places]..sort());
      expect(places.toSet(), hasLength(5));
    }

    final code = find.textContaining(appL10n.digits('49 882'));
    expectInOrder(code);
    await press(tester, code);
    await shoot(tester, 'details_ar');
    expectInOrder(code.last);
    await closeRoom(tester);
  });

  testWidgets('the arrow does what its label says', (tester) async {
    meeting(['Yusuf']);
    await openRoom(tester);
    await press(tester, find.byTooltip('Minimize'));
    expect(opened, ['home']);
    await openRoom(tester, canMinimize: false);
    expect(find.byTooltip('Minimize'), findsNothing);
    await press(tester, find.byTooltip('Open the Mushaf together'));
    expect(opened, ['home', 'mushaf']);
    await closeRoom(tester);
  });

  testWidgets('every button is large enough and has a name', (tester) async {
    final semantics = tester.ensureSemantics();
    meeting(['Yusuf', 'Umar']);
    put('yusuf', const MaglisPeerMeta(displayName: 'Yusuf', mushafPage: 3));
    net.isVideoOn = true;
    Future<void> check() async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }

    await openRoom(tester, size: smallPhone);
    await check();
    await tester.tap(tileOf('Umar'));
    await settle(tester);
    expect(find.bySemanticsLabel(RegExp('Show')), findsOneWidget);
    await tester.tap(tileOf('Umar'));
    await settle(tester);
    await hold(tester, 'Umar');
    await check();
    await press(tester, find.text('Pin'));
    await check();
    await press(tester, find.text('More'));
    await check();
    await tester.tapAt(const Offset(180, 20));
    await settle(tester);
    await openPeople(tester);
    await check();
    await closeRoom(tester);
    semantics.dispose();
  });

  testWidgets('fits in every language, also with large text', (tester) async {
    const long = 'Abdurrahman ibn Abdullah al-Farisi';
    meeting(['Yusuf', long]);
    maglis.setLocalDisplayName(long);
    net
      ..isVideoOn = true
      ..isScreenShareSupported = true;
    for (final size in const [Size(320, 568), Size(640, 360)]) {
      for (final lang in AppLanguage.values) {
        for (final textScale in [1.0, 2.0]) {
          app.setLanguage(lang);
          put(
            'yusuf',
            const MaglisPeerMeta(displayName: long, mushafPage: 604),
          );
          final reason = '${lang.name} $size $textScale';
          final l10n = appL10n;
          await openRoom(tester, size: size, textScale: textScale);
          expect(tester.takeException(), isNull, reason: reason);
          await press(tester, find.text(l10n.homeMore));
          expect(tester.takeException(), isNull, reason: '$reason more');
          await tester.ensureVisible(find.text(l10n.roomSpeakerView));
          await press(tester, find.text(l10n.roomSpeakerView));
          expect(tester.takeException(), isNull, reason: '$reason speaker');
          await tester.longPress(named('_VideoTile').first);
          await settle(tester);
          expect(find.text(l10n.roomPin), findsOneWidget, reason: reason);
          expect(tester.takeException(), isNull, reason: '$reason menu');
          await tester.tapAt(const Offset(2, 2));
          await settle(tester);
          await openPeople(tester);
          expect(tester.takeException(), isNull, reason: '$reason people');
          await closeRoom(tester);
          maglis.showSessionForTesting(null);
          maglis.showSessionForTesting(session);
        }
      }
    }
  });

  testWidgets('shots', skip: shots == null, (tester) async {
    for (final lang in [AppLanguage.en, AppLanguage.ar]) {
      app.setLanguage(lang);
      final l10n = appL10n;
      final bool isArabic = lang == AppLanguage.ar;
      final others = isArabic
          ? ['يوسف', 'عمر', 'زيد']
          : ['Yusuf', 'Umar', 'Zaid'];
      maglis.setLocalDisplayName(isArabic ? 'مريم' : 'Maryam');
      for (final (size, tag) in const [
        (phone, 'phone'),
        (smallPhone, 'small'),
        (Size(740, 360), 'lying'),
        (wide, 'wide'),
      ]) {
        String name(String what) => '${what}_${tag}_${lang.name}';
        Future<void> shot(String what) => shoot(tester, name(what));

        meeting(others.sublist(0, 1));
        await openRoom(tester, size: size);
        await shot('two');
        final ids = [for (final name in others) name.toLowerCase()];
        put(ids[0], MaglisPeerMeta(displayName: others[0], mushafPage: 5));
        maglis.showSpeakersForTesting({ids[0]}, main: ids[0]);
        await settle(tester);
        await shot('two_mushaf');
        await closeRoom(tester);

        maglis.showSessionForTesting(null);
        meeting(others.sublist(0, 2));
        put(
          ids[1],
          MaglisPeerMeta(
            displayName: others[1],
            handRaised: true,
            micMuted: true,
          ),
        );
        maglis.showSpeakersForTesting({ids[0]}, main: ids[0]);
        await openRoom(tester, size: size);
        await shot('three_speaking');
        await tester.longPress(tileOf(others[0]));
        await settle(tester);
        await shot('menu');
        await press(tester, find.text(l10n.roomPin));
        await shot('pinned');
        await press(tester, find.text(l10n.homeMore));
        await shot('more');
        await tester.tapAt(const Offset(180, 20));
        await settle(tester);
        await openPeople(tester);
        await shot('people');
        await closeRoom(tester);

        maglis.showSessionForTesting(null);
        meeting(others);
        await openRoom(tester, size: size);
        await tester.longPress(tileOf(others[2]));
        await settle(tester);
        await press(tester, find.text(l10n.roomPin));
        await shot('four_pinned');
        await closeRoom(tester);
        maglis.showSessionForTesting(null);
      }
    }
  });
}
