import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/meeting_ui.dart';
import 'package:p2p_rooms/p2p_rooms.dart' hide MeetingSession;
// The chat extension is internal to the package's meeting UI.
// ignore: implementation_imports
import 'package:p2p_rooms/src/ui/meeting_chat_extension.dart';
import 'package:quran_meeting/meeting/quran_meeting_feature.dart';
import 'package:quran_meeting/meeting/services/p2p_meeting_service.dart';
import 'package:quran_meeting/schedule/models/schedule_meeting.dart';
import 'package:quran_meeting/schedule/models/scheduled_meeting.dart';

class _FakeExtensionContext implements ExtensionContext {
  final List<(String, Object?)> sent = [];

  @override
  Future<SendReport> send(
    String topic,
    Object? data, {
    String? to,
    DataReliability reliability = DataReliability.reliable,
  }) async {
    sent.add((topic, data));
    return const SendReport(
      deliveredTo: <String>[],
      dropped: <String>[],
      failed: <String, Object>{},
      sizeBytes: 0,
    );
  }

  @override
  void emit(Object payload) {}

  @override
  void log(String message) {}

  @override
  List<ParticipantInfo> get participants => const [];

  @override
  String get hostId => 'host-1';

  @override
  bool get isHost => true;

  @override
  String get roomId => 'room-1';

  @override
  String get selfId => 'self-1';
}

void main() {
  group('Meeting controller and services', () {
    final sampleMeeting = ScheduledMeeting(
      id: 'meeting-123',
      title: 'O-U,U,Oc OU,O�O�U^USO_',
      roomPassword: 'StrongPassword99',
      isHost: true,
      schedule: MeetingSchedule(
        type: MeetingScheduleType.oneTime,
        date: DateTime(2026, 11, 27),
        time: const TimeOfDay(hour: 18, minute: 0),
      ),
    );

    test('P2PMeetingService derives deterministic 32-byte Nostr secret', () {
      final secret1 = P2PMeetingService.deriveNostrSecret(sampleMeeting);
      final secret2 = P2PMeetingService.deriveNostrSecret(
        sampleMeeting.copyWith(isHost: false),
      );
      expect(secret1.length, 32);
      expect(secret1, equals(secret2));
    });

    test('P2PMeetingService builds ICE config with public STUN', () {
      final ice = P2PMeetingService.buildIceConfig();
      expect(ice.servers, isNotEmpty);
    });

    test(
      'MeetingChatExtension ignores self messages to prevent duplicates',
      () async {
        final received = <(String, String)>[];
        final ext = MeetingChatExtension(
          id: 'quran_meeting_chat',
          selfId: 'self-1',
          onIncomingMessage: (senderId, text) => received.add((senderId, text)),
        );
        final ctx = _FakeExtensionContext();
        ext.attach(ctx);

        await ext.sendMessage('OU,O3U,OU. O1U,USU�U.');
        expect(ctx.sent.length, 1);

        // Simulate echo from self: must be ignored
        ext.onMessage(
          const ExtensionMessage(
            senderId: 'self-1',
            topic: 'msg',
            data: {'t': 'OU,O3U,OU. O1U,USU�U.'},
            kind: DataKind.json,
            reliability: DataReliability.reliable,
          ),
        );
        expect(received, isEmpty);

        // Simulate message from remote peer: must be delivered once
        ext.onMessage(
          const ExtensionMessage(
            senderId: 'peer-2',
            topic: 'msg',
            data: {'t': 'U^O1U,USU�U. OU,O3U,OU.'},
            kind: DataKind.json,
            reliability: DataReliability.reliable,
          ),
        );
        expect(received, [('peer-2', 'U^O1U,USU�U. OU,O3U,OU.')]);
        ext.detach();
      },
    );

    test('MeetingFocus reports its target correctly', () {
      const shareFocus = MeetingFocus.share('peer-1');
      const camFocus = MeetingFocus.camera('peer-2');

      expect(shareFocus.kind, MeetingFocusKind.share);
      expect(shareFocus.participantId, 'peer-1');
      expect(camFocus.kind, MeetingFocusKind.camera);
      expect(camFocus.participantId, 'peer-2');
    });

    MeetingRoomController newController() => MeetingRoomController(
      connector: P2PMeetingService().connectorFor(sampleMeeting),
      expectHost: true,
    );

    test('MeetingRoomController is safe before joining and leaves', () async {
      final controller = newController();
      expect(controller.phase, MeetingPhase.idle);
      expect(controller.room, isNull);

      // Safe no-ops before a room exists.
      controller.setChatOpen(true);
      controller.clearFocus();
      await controller.toggleMic();
      await controller.toggleCamera();
      await controller.toggleScreenShare();

      await controller.leave();
      expect(controller.phase, MeetingPhase.ended);

      // Leave/end must stay idempotent after the meeting ended.
      await controller.leave();
      await controller.endForAll();
      expect(controller.phase, MeetingPhase.ended);
      await controller.close();
    });

    test('MeetingRoomController endForAll transitions to ended', () async {
      final controller = newController();
      await controller.endForAll();
      expect(controller.phase, MeetingPhase.ended);
      await controller.close();
    });

    test('QuranMeetingFeature keeps the board state', () async {
      final feature = QuranMeetingFeature(meeting: sampleMeeting);
      expect(feature.isMushafOpen, isFalse);
      await feature.setInteractiveMushaf(isOpen: true, page: 42);
      expect(feature.isMushafOpen, isTrue);
      expect(feature.mushafPage, 42);
      feature.toggleMushafFullScreen();
      expect(feature.isMushafFullScreen, isTrue);
      await feature.setInteractiveMushaf(isOpen: false);
      expect(feature.isMushafFullScreen, isFalse);
      feature.dispose();
    });

    test('MeetingChatMessage stores sender and self flags cleanly', () {
      final msg = MeetingChatEntry(
        id: '1',
        senderId: 'self-1',
        senderName: 'O�O-U.O_',
        text: 'U.O�O-O"OU<',
        timestamp: DateTime(2026, 11, 27, 14, 0),
        isSelf: true,
      );
      expect(msg.isSelf, isTrue);
      expect(msg.senderName, 'O�O-U.O_');
    });
  });
}
