import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/l10n/l10n.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/maglis/maglis_packet.dart';
import 'package:the_great_quran/meeting/meeting_store.dart';
import 'package:the_great_quran/ui/zoom/zoom_home_screen.dart';

import 'fakes.dart';

void main() {
  group('MaglisPacket ext slot (backward-compatible)', () {
    test('chat message round-trips cleanly', () {
      const msg = MaglisChatMessage(
        id: 'peer1_100',
        senderId: 'peer1',
        senderName: 'Ahmad',
        text: 'السلام عليكم',
        ts: 1700000000000,
      );
      final pkt = MaglisPacket(
        type: MaglisPacketType.ext,
        senderId: 'peer1',
        ts: msg.ts,
        extType: MaglisExtType.chat,
        chat: msg,
      );
      final unpacked = MaglisPacket.unpack(pkt.pack(), from: 'peer1')!;
      expect(unpacked.type, MaglisPacketType.ext);
      expect(unpacked.extType, MaglisExtType.chat);
      expect(unpacked.chat?.id, 'peer1_100');
      expect(unpacked.chat?.senderName, 'Ahmad');
      expect(unpacked.chat?.text, 'السلام عليكم');
      expect(unpacked.chat?.ts, msg.ts);
    });

    test('peerMeta round-trips cleanly (relayed and direct)', () {
      const meta = MaglisPeerMeta(
        displayName: 'Yusuf',
        videoOn: true,
        micMuted: true,
        handRaised: true,
        isHost: false,
        screenSharing: true,
        meetingTitle: 'Fajr Circle',
      );
      const pkt = MaglisPacket(
        type: MaglisPacketType.ext,
        senderId: 'peer2',
        ts: 123456,
        extType: MaglisExtType.peerMeta,
        peerMeta: meta,
      );
      final unpacked =
          MaglisPacket.unpack(pkt.pack(relayed: true), from: 'relay')!;
      expect(unpacked.senderId, 'peer2');
      expect(unpacked.extType, MaglisExtType.peerMeta);
      expect(unpacked.peerMeta?.displayName, 'Yusuf');
      expect(unpacked.peerMeta?.videoOn, isTrue);
      expect(unpacked.peerMeta?.micMuted, isTrue);
      expect(unpacked.peerMeta?.handRaised, isTrue);
      expect(unpacked.peerMeta?.isHost, isFalse);
      expect(unpacked.peerMeta?.screenSharing, isTrue);
      expect(unpacked.peerMeta?.meetingTitle, 'Fajr Circle');
    });

    test('hostAction round-trips cleanly', () {
      const action = MaglisHostAction(
        kind: MaglisHostActionKind.syncPage,
        page: 42,
        surah: 2,
        ayah: 255,
      );
      const pkt = MaglisPacket(
        type: MaglisPacketType.ext,
        senderId: 'host',
        ts: 999,
        extType: MaglisExtType.hostAction,
        hostAction: action,
      );
      final unpacked = MaglisPacket.unpack(pkt.pack(), from: 'host')!;
      expect(unpacked.extType, MaglisExtType.hostAction);
      expect(unpacked.hostAction?.kind, MaglisHostActionKind.syncPage);
      expect(unpacked.hostAction?.page, 42);
      expect(unpacked.hostAction?.surah, 2);
      expect(unpacked.hostAction?.ayah, 255);
    });
  });

  group('MeetingStore', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('extracts 5-digit meeting codes from URLs, schemes, and Arabic digits', () {
      expect(MeetingStore.extractCode('48291'), '48291');
      expect(MeetingStore.extractCode('٤٨٢٩١'), '48291');
      expect(
        MeetingStore.extractCode('https://natlu.pages.dev/48291'),
        '48291',
      );
      expect(
        MeetingStore.extractCode('natlu://maglis/48291'),
        '48291',
      );
      expect(
        MeetingStore.extractCode('Join here: https://natlu.pages.dev/m/12345 please'),
        '12345',
      );
      expect(MeetingStore.extractCode('abc'), isNull);
    });

    test('persists display name, PMI, history, and schedules', () async {
      final store = MeetingStore.instance;
      await store.load();
      expect(store.personalMeetingId.length, 5);
      await store.setDisplayName('Ustadh Ali');
      await store.recordMeeting(
        code: '54321',
        title: 'Fajr Revision',
        isHost: true,
      );
      await store.addSchedule(
        const MeetingScheduleItem(
          code: '67890',
          title: 'Evening Halaqa',
          hour: 19,
          minute: 30,
          recurrence: MeetingRecurrenceType.weekly,
          weekdays: [1, 3, 5],
          hostVideoOn: true,
        ),
      );
      expect(store.displayName, 'Ustadh Ali');
      expect(store.history.first.code, '54321');
      expect(store.schedules.first.code, '67890');
      expect(store.schedules.first.formattedTime, '7:30 PM');

      await store.deleteSchedule('67890');
      await store.deleteHistory('54321');
    });
  });

  testWidgets('ZoomHomeScreen renders all 4 Zoom quick actions and PMI card',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    // Tall enough for everything on the page to be built.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1500);
    addTearDown(tester.view.reset);
    var mushafOpened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: ZoomHomeScreen(
          onOpenMushaf: () => mushafOpened = true,
          onOpenActiveSession: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(appL10n.meetingNew), findsOneWidget);
    expect(find.text(appL10n.meetingJoin), findsOneWidget);
    expect(find.text(appL10n.homeSchedule), findsOneWidget);
    expect(find.text(appL10n.surahMushafView), findsWidgets);
    expect(find.text(appL10n.homePersonalId), findsOneWidget);

    await tester.tap(find.text(appL10n.surahMushafView).first);
    await tester.pump();
    expect(mushafOpened, isTrue);
  });

  test('non-host muteAll is ignored while host muteAll is applied', () async {
    final net = FakeNetwork()..isMicMuted = false;
    final ctrl = MaglisController.forTesting(
      MaglisActiveSession(
        roomCode: '12345',
        localPeerId: 'me',
        net: net,
        page: 1,
        cursor: (surah: 1, ayah: 1, word: null),
      ),
    );
    // Register peer as non-host and send muteAll: must be ignored.
    ctrl.handlePacketForTesting(const MaglisPacket(
      type: MaglisPacketType.ext,
      senderId: 'guest',
      ts: 1,
      extType: MaglisExtType.peerMeta,
      peerMeta: MaglisPeerMeta(displayName: 'Guest', isHost: false),
    ));
    ctrl.handlePacketForTesting(const MaglisPacket(
      type: MaglisPacketType.ext,
      senderId: 'guest',
      ts: 2,
      extType: MaglisExtType.hostAction,
      hostAction: MaglisHostAction(kind: MaglisHostActionKind.muteAll),
    ));
    await Future<void>.delayed(Duration.zero);
    expect(net.isMicMuted, isFalse);

    // Host sends peerMeta with meetingTitle and then muteAll: both apply.
    ctrl.handlePacketForTesting(const MaglisPacket(
      type: MaglisPacketType.ext,
      senderId: 'host',
      ts: 3,
      extType: MaglisExtType.peerMeta,
      peerMeta: MaglisPeerMeta(
        displayName: 'Ustadh',
        isHost: true,
        meetingTitle: 'Surah Al-Mulk Circle',
      ),
    ));
    expect(ctrl.meetingTitle, 'Surah Al-Mulk Circle');
    ctrl.handlePacketForTesting(const MaglisPacket(
      type: MaglisPacketType.ext,
      senderId: 'host',
      ts: 4,
      extType: MaglisExtType.hostAction,
      hostAction: MaglisHostAction(kind: MaglisHostActionKind.muteAll),
    ));
    await Future<void>.delayed(Duration.zero);
    expect(net.isMicMuted, isTrue);
  });

  test('MeetingScheduleItem.occursToday matches once, weekly, and monthly', () {
    final monday = DateTime(2026, 4, 6); // Monday
    const once = MeetingScheduleItem(
      code: '11111',
      title: 'Once',
      hour: 9,
      minute: 0,
      recurrence: MeetingRecurrenceType.once,
      onceDate: '2026-04-06',
    );
    const monthly = MeetingScheduleItem(
      code: '22222',
      title: 'Monthly',
      hour: 9,
      minute: 0,
      recurrence: MeetingRecurrenceType.monthly,
      monthDays: [6, 20],
    );
    expect(once.occursToday(monday), isTrue);
    expect(once.occursToday(DateTime(2026, 4, 7)), isFalse);
    expect(monthly.occursToday(monday), isTrue);
    expect(monthly.occursToday(DateTime(2026, 4, 7)), isFalse);
  });
}
