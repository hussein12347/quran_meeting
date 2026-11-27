import 'dart:convert';

import 'package:flutter/material.dart';

enum MeetingScheduleType { oneTime, recurring }

class ScheduleMeetingModel {
  const ScheduleMeetingModel({
    required this.type,
    this.date,
    this.time,
    this.recurringSchedule = const {},
  });

  final MeetingScheduleType type;

  /// Selected date when [type] is [MeetingScheduleType.oneTime].
  final DateTime? date;

  /// Selected time when [type] is [MeetingScheduleType.oneTime].
  final TimeOfDay? time;

  /// Map of weekday (DateTime.sunday .. DateTime.saturday) to selected times
  /// when [type] is [MeetingScheduleType.recurring].
  final Map<int, List<TimeOfDay>> recurringSchedule;

  bool get isOneTime => type == MeetingScheduleType.oneTime;
  bool get isRecurring => type == MeetingScheduleType.recurring;

  static String encodeTime(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  static TimeOfDay decodeTime(String raw) {
    final parts = raw.split(':');
    return TimeOfDay(
      hour: int.parse(parts[0]),
      minute: int.parse(parts[1]),
    );
  }

  String? get encodedRecurringSchedule {
    if (recurringSchedule.isEmpty) return null;
    final map = <String, List<String>>{
      for (final entry in recurringSchedule.entries)
        entry.key.toString(): entry.value.map(encodeTime).toList(),
    };
    return jsonEncode(map);
  }

  static Map<int, List<TimeOfDay>> decodeRecurringSchedule(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return {
      for (final entry in decoded.entries)
        int.parse(entry.key): (entry.value as List<dynamic>)
            .map((e) => decodeTime(e as String))
            .toList(),
    };
  }

  ScheduleMeetingModel copyWith({
    MeetingScheduleType? type,
    DateTime? date,
    TimeOfDay? time,
    Map<int, List<TimeOfDay>>? recurringSchedule,
  }) {
    return ScheduleMeetingModel(
      type: type ?? this.type,
      date: date ?? this.date,
      time: time ?? this.time,
      recurringSchedule: recurringSchedule ?? this.recurringSchedule,
    );
  }
}
