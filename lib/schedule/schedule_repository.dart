import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:quran_meeting/core/services/notification_service.dart';
import 'package:quran_meeting/core/storage/app_database.dart';
import 'package:quran_meeting/core/storage/database_schema.dart';
import 'package:quran_meeting/schedule/models/scheduled_meeting.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Thrown when a scheduled meeting cannot be persisted.
class ScheduleStorageException implements Exception {
  const ScheduleStorageException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Owns persistence and notifications for scheduled meetings.
///
/// No UI, no state: the [ScheduleController] decides what to display.
class ScheduleRepository {
  ScheduleRepository(this._db);

  final AppDatabase _db;

  int _notificationId(String raw) => raw.hashCode & 0x7FFFFFFF;

  Future<void> _scheduleMeetingNotifications(ScheduledMeeting meeting) async {
    try {
      if (!meeting.notificationsEnabled) return;

      final prefs = await SharedPreferences.getInstance();
      final notificationsEnabled =
          prefs.getBool('notificationsEnabled') ?? true;
      if (!notificationsEnabled) return;

      final schedule = meeting.schedule;

      if (schedule.isOneTime) {
        final date = schedule.date;
        final time = schedule.time;
        if (date == null || time == null) return;

        final target = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        );
        if (target.isBefore(DateTime.now())) return;

        await NotificationService.showScheduledNotification(
          isDaily: false,
          id: _notificationId(meeting.id),
          title: meeting.title,
          body: _formatTime(time.hour, time.minute),
          hour: time.hour,
          minute: time.minute,
          day: date.day,
          month: date.month,
          year: date.year,
          payload: meeting.id,
        );
        return;
      }

      for (final entry in schedule.recurringSchedule.entries) {
        final weekday = entry.key;
        for (final time in entry.value) {
          final id = _notificationId(
            '${meeting.id}_${weekday}_${time.hour}_${time.minute}',
          );
          await NotificationService.showScheduledNotification(
            isDaily: false,
            matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
            id: id,
            title: meeting.title,
            body: _formatTime(time.hour, time.minute),
            hour: time.hour,
            minute: time.minute,
            weekday: weekday,
            payload: meeting.id,
          );
        }
      }
    } catch (e) {
      debugPrint('Failed to schedule notification: $e');
    }
  }

  Future<void> _cancelMeetingNotifications(ScheduledMeeting meeting) async {
    try {
      if (meeting.schedule.isOneTime) {
        await NotificationService.cancelNotification(
          id: _notificationId(meeting.id),
        );
        return;
      }

      for (final entry in meeting.schedule.recurringSchedule.entries) {
        final weekday = entry.key;
        for (final time in entry.value) {
          final id = _notificationId(
            '${meeting.id}_${weekday}_${time.hour}_${time.minute}',
          );
          await NotificationService.cancelNotification(id: id);
        }
      }
    } catch (e) {
      debugPrint('Failed to cancel notification: $e');
    }
  }

  static String _formatTime(int hour, int minute) {
    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
  }

  Future<List<ScheduledMeeting>> getMeetings() async {
    try {
      final rows = await _db.selectUsingQuery(
        query:
            'SELECT * FROM $meetingScheduleTable ORDER BY $kMeetingCreatedAtColumn DESC',
      );
      final meetings = rows.map(ScheduledMeeting.fromMap).toList();
      if (Platform.isWindows) {
        for (final meeting in meetings) {
          if (meeting.schedule.isRecurring && meeting.notificationsEnabled) {
            await _scheduleMeetingNotifications(meeting);
          }
        }
      }
      return meetings;
    } catch (e) {
      throw ScheduleStorageException('Could not load meetings: $e');
    }
  }

  Future<ScheduledMeeting> saveMeeting(ScheduledMeeting meeting) async {
    try {
      final inserted = await _db.insert(
        tableName: meetingScheduleTable,
        values: meeting.toMap(),
      );
      if (!inserted) {
        throw const ScheduleStorageException('Failed to save meeting');
      }
      await _scheduleMeetingNotifications(meeting);
      return meeting;
    } on ScheduleStorageException {
      rethrow;
    } catch (e) {
      throw ScheduleStorageException('Could not save meeting: $e');
    }
  }

  Future<ScheduledMeeting> updateMeeting(ScheduledMeeting meeting) async {
    try {
      final existingRows = await _db.selectUsingQuery(
        query:
            'SELECT * FROM $meetingScheduleTable WHERE $kMeetingIdColumn = ?',
        arguments: [meeting.id],
      );
      if (existingRows.isNotEmpty) {
        await _cancelMeetingNotifications(
          ScheduledMeeting.fromMap(existingRows.first),
        );
      }

      final updated = await _db.update(
        tableName: meetingScheduleTable,
        columnIdName: kMeetingIdColumn,
        id: meeting.id,
        values: meeting.toMap(),
      );
      if (!updated) {
        throw const ScheduleStorageException('Failed to update meeting');
      }

      await _scheduleMeetingNotifications(meeting);
      return meeting;
    } on ScheduleStorageException {
      rethrow;
    } catch (e) {
      throw ScheduleStorageException('Could not update meeting: $e');
    }
  }

  /// Saves a meeting imported from a share link and reports whether it
  /// replaced an existing one.
  Future<({ScheduledMeeting meeting, bool isUpdated})> upsertMeetingFromLink(
    ScheduledMeeting meeting,
  ) async {
    try {
      final existingRows = await _db.selectUsingQuery(
        query:
            'SELECT * FROM $meetingScheduleTable WHERE $kMeetingIdColumn = ?',
        arguments: [meeting.id],
      );

      if (existingRows.isEmpty) {
        final saved = await saveMeeting(
          meeting.copyWith(isHost: false, notificationsEnabled: true),
        );
        return (meeting: saved, isUpdated: false);
      }

      final existing = ScheduledMeeting.fromMap(existingRows.first);
      final updatedModel = meeting.copyWith(
        isHost: existing.isHost,
        notificationsEnabled: existing.notificationsEnabled,
        createdAt: existing.createdAt ?? meeting.createdAt,
      );
      final updated = await updateMeeting(updatedModel);
      return (meeting: updated, isUpdated: true);
    } on ScheduleStorageException {
      rethrow;
    } catch (e) {
      throw ScheduleStorageException('Could not import meeting: $e');
    }
  }

  Future<void> deleteMeeting(ScheduledMeeting meeting) async {
    try {
      await _cancelMeetingNotifications(meeting);
      final deleted = await _db.delete(
        tableName: meetingScheduleTable,
        id: meeting.id,
        columnIdName: kMeetingIdColumn,
      );
      if (!deleted) {
        throw const ScheduleStorageException('Failed to delete meeting');
      }
    } on ScheduleStorageException {
      rethrow;
    } catch (e) {
      throw ScheduleStorageException('Could not delete meeting: $e');
    }
  }
}
