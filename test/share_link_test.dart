import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_meeting/features/schedule/data/models/schedule_meeting_model.dart';
import 'package:quran_meeting/features/schedule/data/models/scheduled_meeting_item_model.dart';

void main() {
  group('Meeting share link and code round-trip', () {
    test('oneTime meeting round-trips via URI, code, and full share text', () {
      final original = ScheduledMeetingItemModel(
        id: '1732660000001',
        title: 'تلاوة سورة الكهف',
        roomPassword: 'SecretPassword123',
        isHost: true,
        schedule: ScheduleMeetingModel(
          type: MeetingScheduleType.oneTime,
          date: DateTime(2026, 11, 27),
          time: const TimeOfDay(hour: 16, minute: 30),
        ),
      );

      final uri = original.toShareUri();
      final webUri = original.toShareWebUri();
      final code = original.toShareCode();
      final fullText = original.toShareText();

      expect(uri.scheme, 'quranmeeting');
      expect(uri.host, 'meeting');
      expect(webUri.scheme, 'https');
      expect(code.startsWith('QM:'), isTrue);
      expect(code.contains('='), isFalse);

      for (final parsed in [
        ScheduledMeetingItemModel.tryFromShareUri(uri),
        ScheduledMeetingItemModel.tryFromShareUri(webUri),
        ScheduledMeetingItemModel.tryFromShareInput(uri.toString()),
        ScheduledMeetingItemModel.tryFromShareInput(webUri.toString()),
        ScheduledMeetingItemModel.tryFromShareInput(code),
        ScheduledMeetingItemModel.tryFromShareInput(fullText),
      ]) {
        expect(parsed, isNotNull);
        expect(parsed!.id, original.id);
        expect(parsed.title, original.title);
        expect(parsed.effectivePassword, original.effectivePassword);
        expect(parsed.isHost, isFalse);
        expect(parsed.schedule.type, MeetingScheduleType.oneTime);
        expect(parsed.schedule.date, original.schedule.date);
        expect(parsed.schedule.time, original.schedule.time);
      }
    });

    test('recurring meeting round-trips via URI and code', () {
      final original = ScheduledMeetingItemModel(
        id: '1732660000002',
        title: 'حلقة حفظ جزء عم',
        roomPassword: 'RecurringSecret99',
        isHost: true,
        schedule: const ScheduleMeetingModel(
          type: MeetingScheduleType.recurring,
          recurringSchedule: {
            DateTime.sunday: [TimeOfDay(hour: 15, minute: 0), TimeOfDay(hour: 20, minute: 30)],
            DateTime.monday: [TimeOfDay(hour: 17, minute: 0)],
          },
        ),
      );

      final parsed = ScheduledMeetingItemModel.tryFromShareInput(
        original.toShareText(),
      );

      expect(parsed, isNotNull);
      expect(parsed!.id, original.id);
      expect(parsed.title, original.title);
      expect(parsed.effectivePassword, original.effectivePassword);
      expect(parsed.schedule.type, MeetingScheduleType.recurring);
      expect(
        parsed.schedule.recurringSchedule[DateTime.sunday],
        const [TimeOfDay(hour: 15, minute: 0), TimeOfDay(hour: 20, minute: 30)],
      );
      expect(
        parsed.schedule.recurringSchedule[DateTime.monday],
        const [TimeOfDay(hour: 17, minute: 0)],
      );
    });
  });
}

