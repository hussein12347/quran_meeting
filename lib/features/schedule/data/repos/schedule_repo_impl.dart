import 'dart:io' show Platform;

import 'package:dartz/dartz.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:quran_meeting/core/utiles/const/const.dart';
import 'package:quran_meeting/core/utiles/data_base/my_sql_data_base.dart';
import 'package:quran_meeting/core/utiles/error/failure.dart';
import 'package:quran_meeting/core/utiles/notification/local_notification_services.dart';
import 'package:quran_meeting/features/schedule/data/models/scheduled_meeting_item_model.dart';
import 'package:quran_meeting/features/schedule/data/repos/schedule_repo.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ScheduleRepoImpl implements ScheduleRepo {
  ScheduleRepoImpl(this._db);

  final MySqlDataBase _db;

  int _notificationId(String raw) => raw.hashCode & 0x7FFFFFFF;

  Future<void> _scheduleMeetingNotifications(
    ScheduledMeetingItemModel meeting,
  ) async {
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

        await LocalNotificationServices.showScheduledNotification(
          isDaily: false,
          id: _notificationId(meeting.id),
          title: meeting.title,
          body: '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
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
          await LocalNotificationServices.showScheduledNotification(
            isDaily: false,
            matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
            id: id,
            title: meeting.title,
            body: '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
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

  Future<void> _cancelMeetingNotifications(
    ScheduledMeetingItemModel meeting,
  ) async {
    try {
      if (meeting.schedule.isOneTime) {
        await LocalNotificationServices.cancelNotification(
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
          await LocalNotificationServices.cancelNotification(id: id);
        }
      }
    } catch (e) {
      debugPrint('Failed to cancel notification: $e');
    }
  }

  @override
  Future<Either<Failure, List<ScheduledMeetingItemModel>>> getMeetings() async {
    try {
      final rows = await _db.selectUsingQuery(
        query:
            'SELECT * FROM $MeetingSchedule ORDER BY $kMeetingCreatedAtColumn DESC',
      );
      final meetings = rows.map(ScheduledMeetingItemModel.fromMap).toList();
      if (Platform.isWindows) {
        for (final meeting in meetings) {
          if (meeting.schedule.isRecurring && meeting.notificationsEnabled) {
            await _scheduleMeetingNotifications(meeting);
          }
        }
      }
      return Right(meetings);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, ScheduledMeetingItemModel>> saveMeeting(
    ScheduledMeetingItemModel meeting,
  ) async {
    try {
      final inserted = await _db.insert(
        tableName: MeetingSchedule,
        values: meeting.toMap(),
      );
      if (!inserted) {
        return const Left(DatabaseFailure('Failed to save meeting'));
      }
      await _scheduleMeetingNotifications(meeting);
      return Right(meeting);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, ScheduledMeetingItemModel>> updateMeeting(
    ScheduledMeetingItemModel meeting,
  ) async {
    try {
      final existingRows = await _db.selectUsingQuery(
        query: 'SELECT * FROM $MeetingSchedule WHERE $kMeetingIdColumn = ?',
        arguments: [meeting.id],
      );
      if (existingRows.isNotEmpty) {
        final oldMeeting = ScheduledMeetingItemModel.fromMap(
          existingRows.first,
        );
        await _cancelMeetingNotifications(oldMeeting);
      }

      final updated = await _db.update(
        tableName: MeetingSchedule,
        ColumnIDName: kMeetingIdColumn,
        id: meeting.id,
        values: meeting.toMap(),
      );
      if (!updated) {
        return const Left(DatabaseFailure('Failed to update meeting'));
      }

      await _scheduleMeetingNotifications(meeting);
      return Right(meeting);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, ({ScheduledMeetingItemModel meeting, bool isUpdated})>>
      upsertMeetingFromLink(ScheduledMeetingItemModel meeting) async {
    try {
      final existingRows = await _db.selectUsingQuery(
        query: 'SELECT * FROM $MeetingSchedule WHERE $kMeetingIdColumn = ?',
        arguments: [meeting.id],
      );

      if (existingRows.isEmpty) {
        final saved = await saveMeeting(
          meeting.copyWith(isHost: false, notificationsEnabled: true),
        );
        return saved.map((m) => (meeting: m, isUpdated: false));
      }

      final existing = ScheduledMeetingItemModel.fromMap(existingRows.first);
      final updatedModel = meeting.copyWith(
        isHost: existing.isHost,
        notificationsEnabled: existing.notificationsEnabled,
        createdAt: existing.createdAt ?? meeting.createdAt,
      );
      final updated = await updateMeeting(updatedModel);
      return updated.map((m) => (meeting: m, isUpdated: true));
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> deleteMeeting(
    ScheduledMeetingItemModel meeting,
  ) async {
    try {
      await _cancelMeetingNotifications(meeting);
      final deleted = await _db.delete(
        tableName: MeetingSchedule,
        id: meeting.id,
        ColumnIDName: kMeetingIdColumn,
      );
      if (!deleted) {
        return const Left(DatabaseFailure('Failed to delete meeting'));
      }
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }
}

