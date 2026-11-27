import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart' hide MeetingEnded;
import 'package:quran_meeting/features/meeting/data/models/meeting_chat_message.dart';
import 'package:quran_meeting/features/meeting/data/services/meeting_chat_extension.dart';
import 'package:quran_meeting/features/meeting/data/services/p2p_meeting_service.dart';
import 'package:quran_meeting/features/meeting/presentation/manger/cubit/meeting_cubit.dart';
import 'package:quran_meeting/features/schedule/data/models/schedule_meeting_model.dart';
import 'package:quran_meeting/features/schedule/data/models/scheduled_meeting_item_model.dart';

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
  group('Meeting states and services', () {
    final sampleMeeting = ScheduledMeetingItemModel(
      id: 'meeting-123',
      title: 'حلقة التجويد',
      roomPassword: 'StrongPassword99',
      isHost: true,
      schedule: ScheduleMeetingModel(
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

    test('MeetingChatExtension ignores self messages to prevent duplicates', () async {
      final received = <(String, String)>[];
      final ext = MeetingChatExtension(
        selfId: 'self-1',
        onIncomingMessage: (senderId, text) => received.add((senderId, text)),
      );
      final ctx = _FakeExtensionContext();
      ext.attach(ctx);

      await ext.sendMessage('السلام عليكم');
      expect(ctx.sent.length, 1);

      // Simulate echo from self: must be ignored
      ext.onMessage(
        const ExtensionMessage(
          senderId: 'self-1',
          topic: 'msg',
          data: {'t': 'السلام عليكم'},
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
          data: {'t': 'وعليكم السلام'},
          kind: DataKind.json,
          reliability: DataReliability.reliable,
        ),
      );
      expect(received, [('peer-2', 'وعليكم السلام')]);
      ext.detach();
    });

    test('MeetingState types and MeetingFocus behave correctly', () {
      final connecting = MeetingConnecting();
      final waiting = MeetingWaitingForHost(attempt: 2);
      final error = MeetingError('Failed to connect');
      final ended = MeetingEnded();
      const shareFocus = MeetingFocus.share('peer-1');
      const camFocus = MeetingFocus.camera('peer-2');

      expect(connecting, isA<MeetingConnecting>());
      expect(waiting.attempt, 2);
      expect(error.message, 'Failed to connect');
      expect(ended, isA<MeetingEnded>());
      expect(shareFocus.kind, MeetingFocusKind.share);
      expect(shareFocus.participantId, 'peer-1');
      expect(camFocus.kind, MeetingFocusKind.camera);
      expect(camFocus.participantId, 'peer-2');
    });

    test('MeetingCubit starts in MeetingConnecting and handles chat/focus/leave safely', () async {
      final cubit = MeetingCubit(
        meeting: sampleMeeting,
        service: P2PMeetingService(),
      );

      expect(cubit.state, isA<MeetingConnecting>());

      // Safe no-ops before room is connected
      cubit.setChatOpen(true);
      cubit.clearFocus();
      await cubit.toggleMic();
      await cubit.toggleCamera();
      await cubit.toggleScreenShare();
      await cubit.leaveMeeting();
      // Calling leave/end twice should remain idempotent in MeetingEnded
      await cubit.leaveMeeting();
      await cubit.endMeetingForAll();

      expect(cubit.state, isA<MeetingEnded>());
      await cubit.close();
    });

    test('MeetingCubit endMeetingForAll transitions to MeetingEnded safely', () async {
      final cubit = MeetingCubit(
        meeting: sampleMeeting,
        service: P2PMeetingService(),
      );

      await cubit.endMeetingForAll();
      expect(cubit.state, isA<MeetingEnded>());
      await cubit.close();
    });

    test('MeetingChatMessage stores sender and self flags cleanly', () {
      final msg = MeetingChatMessage(
        id: '1',
        senderId: 'self-1',
        senderName: 'أحمد',
        text: 'مرحباً',
        timestamp: DateTime(2026, 11, 27, 14, 0),
        isSelf: true,
      );
      expect(msg.isSelf, isTrue);
      expect(msg.senderName, 'أحمد');
    });
  });
}
