import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:quran_meeting/core/storage/app_database.dart';
import 'package:quran_meeting/schedule/models/schedule_meeting.dart';
import 'package:quran_meeting/schedule/models/scheduled_meeting.dart';
import 'package:quran_meeting/schedule/schedule_repository.dart';

/// Coordinates the scheduled-meetings subsystem.
///
/// Owns the in-memory list, loading flag and one-shot errors. Views listen to
/// [ChangeNotifier] for data and to [errors] for user-facing failures.
class ScheduleController extends ChangeNotifier {
  ScheduleController(this._repository);

  /// App-wide instance shared by the home screen and deep-link handling.
  static final ScheduleController instance = ScheduleController(
    ScheduleRepository(AppDatabase()),
  );

  final ScheduleRepository _repository;
  final List<ScheduledMeeting> _meetings = [];
  final StreamController<String> _errors = StreamController<String>.broadcast();

  bool _isLoading = false;

  List<ScheduledMeeting> get meetings => List.unmodifiable(_meetings);
  bool get isLoading => _isLoading;
  Stream<String> get errors => _errors.stream;

  Future<void> load() async {
    _setLoading(true);
    try {
      final loaded = await _repository.getMeetings();
      _meetings
        ..clear()
        ..addAll(loaded);
      notifyListeners();
    } catch (e) {
      _reportError(e);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> createMeeting({
    required String title,
    required MeetingSchedule schedule,
  }) async {
    _setLoading(true);
    try {
      final newMeeting = ScheduledMeeting(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: title,
        schedule: schedule,
        roomPassword: ScheduledMeeting.generateRoomPassword(),
        isHost: true,
        createdAt: DateTime.now(),
      );
      final saved = await _repository.saveMeeting(newMeeting);
      _meetings.insert(0, saved);
      notifyListeners();
    } catch (e) {
      _reportError(e);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> updateMeeting(ScheduledMeeting meeting) async {
    _setLoading(true);
    try {
      final updated = await _repository.updateMeeting(meeting);
      final index = _meetings.indexWhere((m) => m.id == updated.id);
      if (index != -1) _meetings[index] = updated;
      notifyListeners();
    } catch (e) {
      _reportError(e);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> toggleMeetingNotifications(ScheduledMeeting meeting) {
    return updateMeeting(
      meeting.copyWith(notificationsEnabled: !meeting.notificationsEnabled),
    );
  }

  /// Returns the saved meeting, or `null` when the link is invalid or could
  /// not be stored.
  Future<({ScheduledMeeting meeting, bool isUpdated})?> importMeetingFromLink(
    ScheduledMeeting incoming,
  ) async {
    try {
      final result = await _repository.upsertMeetingFromLink(incoming);
      final index = _meetings.indexWhere((m) => m.id == result.meeting.id);
      if (index != -1) {
        _meetings[index] = result.meeting;
      } else {
        _meetings.insert(0, result.meeting);
      }
      notifyListeners();
      return result;
    } catch (e) {
      _reportError(e);
      return null;
    }
  }

  Future<void> deleteMeeting(ScheduledMeeting meeting) async {
    _setLoading(true);
    try {
      await _repository.deleteMeeting(meeting);
      _meetings.removeWhere((m) => m.id == meeting.id);
      notifyListeners();
    } catch (e) {
      _reportError(e);
    } finally {
      _setLoading(false);
    }
  }

  void _setLoading(bool value) {
    if (_isLoading == value) return;
    _isLoading = value;
    notifyListeners();
  }

  void _reportError(Object error) {
    if (_errors.isClosed) return;
    _errors.add(
      error is ScheduleStorageException ? error.message : error.toString(),
    );
  }

  @override
  void dispose() {
    _errors.close();
    super.dispose();
  }
}
