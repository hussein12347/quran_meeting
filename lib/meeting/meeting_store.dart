import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/maglis_link_service.dart';
import '../core/quran_coordinate.dart';
import '../l10n/l10n.dart';

/// How often a scheduled meeting comes back.
enum MeetingRecurrenceType { once, weekly, monthly, yearlyDates }

class MeetingHistoryItem {
  final String code;
  final String title;
  final bool isHost;
  final DateTime joinedAt;

  const MeetingHistoryItem({
    required this.code,
    required this.title,
    required this.isHost,
    required this.joinedAt,
  });

  String get shareUrl => MaglisLinkService.formatUrl(code);

  Map<String, dynamic> toJson() => {
        'code': code,
        'title': title,
        'isHost': isHost,
        'joinedAt': joinedAt.toIso8601String(),
      };

  static MeetingHistoryItem? fromJson(Map<String, dynamic> m) {
    final code = (m['code'] as String?)?.trim() ?? '';
    if (code.length != 5) return null;
    final joinedAt = DateTime.tryParse((m['joinedAt'] as String?) ?? '') ??
        DateTime.now();
    return MeetingHistoryItem(
      code: code,
      title: ((m['title'] as String?) ?? '').trim().isNotEmpty
          ? (m['title'] as String).trim()
          : appL10n.appName,
      isHost: (m['isHost'] as bool?) ?? false,
      joinedAt: joinedAt,
    );
  }
}

class MeetingScheduleItem {
  final String code;
  final String title;
  final int hour;
  final int minute;
  final MeetingRecurrenceType recurrence;

  /// One-off date formatted as `YYYY-MM-DD` when [recurrence] is `once`.
  final String? onceDate;

  /// Weekday numbers (DateTime.monday=1 .. DateTime.sunday=7).
  final List<int> weekdays;

  /// Month days (1..31).
  final List<int> monthDays;

  /// Specific dates formatted as `YYYY-MM-DD`.
  final List<String> yearlyDates;

  final bool hostVideoOn;

  const MeetingScheduleItem({
    required this.code,
    required this.title,
    required this.hour,
    required this.minute,
    this.recurrence = MeetingRecurrenceType.once,
    this.onceDate,
    this.weekdays = const [],
    this.monthDays = const [],
    this.yearlyDates = const [],
    this.hostVideoOn = false,
  });

  String get shareUrl => MaglisLinkService.formatUrl(code);

  String get formattedTime {
    final h12 = hour % 12 == 0 ? 12 : hour % 12;
    final m = minute.toString().padLeft(2, '0');
    final suffix = hour >= 12 ? 'PM' : 'AM';
    return '$h12:$m $suffix';
  }

  bool occursToday(DateTime now) {
    final todayKey = _dateKey(now);
    return switch (recurrence) {
      MeetingRecurrenceType.once => onceDate == null || onceDate == todayKey,
      MeetingRecurrenceType.weekly =>
        weekdays.isEmpty || weekdays.contains(now.weekday),
      MeetingRecurrenceType.monthly =>
        monthDays.isEmpty || monthDays.contains(now.day),
      MeetingRecurrenceType.yearlyDates => yearlyDates.contains(todayKey),
    };
  }

  /// When it starts next, or null once a single meeting is over. It counts as
  /// still to come for an hour after its time, so latecomers find it.
  DateTime? nextStart(DateTime now) {
    for (int i = 0; i <= 366; i++) {
      final day = DateTime(now.year, now.month, now.day + i);
      if (!occursToday(day)) continue;
      final start = DateTime(day.year, day.month, day.day, hour, minute);
      if (start.add(const Duration(hours: 1)).isAfter(now)) return start;
    }
    return null;
  }

  static String _dateKey(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  Map<String, dynamic> toJson() => {
        'code': code,
        'title': title,
        'hour': hour,
        'minute': minute,
        'recurrence': recurrence.index,
        if (onceDate != null) 'onceDate': onceDate,
        'weekdays': weekdays,
        'monthDays': monthDays,
        'yearlyDates': yearlyDates,
        'hostVideoOn': hostVideoOn,
      };

  static MeetingScheduleItem? fromJson(Map<String, dynamic> m) {
    final code = (m['code'] as String?)?.trim() ?? '';
    if (code.length != 5) return null;
    final recIdx = ((m['recurrence'] as int?) ?? 0)
        .clamp(0, MeetingRecurrenceType.values.length - 1);
    return MeetingScheduleItem(
      code: code,
      title: ((m['title'] as String?) ?? '').trim().isNotEmpty
          ? (m['title'] as String).trim()
          : appL10n.scheduleDefaultTitle,
      hour: ((m['hour'] as int?) ?? 9).clamp(0, 23),
      minute: ((m['minute'] as int?) ?? 0).clamp(0, 59),
      recurrence: MeetingRecurrenceType.values[recIdx],
      onceDate: m['onceDate'] as String?,
      weekdays: (m['weekdays'] as List?)?.cast<int>() ?? const [],
      monthDays: (m['monthDays'] as List?)?.cast<int>() ?? const [],
      yearlyDates: (m['yearlyDates'] as List?)?.cast<String>() ?? const [],
      hostVideoOn: (m['hostVideoOn'] as bool?) ?? false,
    );
  }
}

/// What the meetings remember on this device: the name others see, the personal
/// meeting ID, how to join, past meetings and scheduled ones. Uses `SharedPreferences` JSON to stay zero-dependency and web/desktop safe.
class MeetingStore extends ChangeNotifier {
  MeetingStore._();
  static final MeetingStore instance = MeetingStore._();

  static const String _kDisplayName = 'qm_display_name';
  static const String _kPmi = 'qm_personal_meeting_id';
  static const String _kHistory = 'qm_meeting_history';
  static const String _kSchedules = 'qm_meeting_schedules';
  static const String _kJoinMuted = 'qm_join_muted';
  static const String _kJoinWithCamera = 'qm_join_with_camera';
  static const int _maxHistory = 30;

  bool _loaded = false;
  String _displayName = '';
  String _personalMeetingId = '';
  bool _joinMuted = false;
  bool _joinWithCamera = true;
  List<MeetingHistoryItem> _history = [];
  List<MeetingScheduleItem> _schedules = [];

  bool get isLoaded => _loaded;
  String get displayName => _displayName;

  /// How the switches stand when a meeting is about to start or be joined.
  bool get joinMuted => _joinMuted;
  bool get joinWithCamera => _joinWithCamera;
  String get personalMeetingId {
    if (_personalMeetingId.length != 5) {
      _personalMeetingId = generateRoomCode();
    }
    return _personalMeetingId;
  }

  List<MeetingHistoryItem> get history => List.unmodifiable(_history);
  List<MeetingScheduleItem> get schedules => List.unmodifiable(_schedules);

  /// The scheduled meetings with their next start, the soonest one first.
  List<(MeetingScheduleItem, DateTime?)> upcoming(DateTime now) =>
      [for (final item in _schedules) (item, item.nextStart(now))]
        ..sort((a, b) => switch ((a.$2, b.$2)) {
              (final x?, final y?) => x.compareTo(y),
              (null, null) => 0,
              (null, _) => 1,
              _ => -1,
            });

  static String generateRoomCode() =>
      '${10000 + Random.secure().nextInt(90000)}';

  static String formatCodeSpaced(String code) {
    final clean = QuranTypography.toWesternDigits(code).trim();
    if (clean.length == 5) {
      return '${clean.substring(0, 2)} ${clean.substring(2)}';
    }
    return clean;
  }

  static String? extractCode(String raw) {
    final normalized = QuranTypography.toWesternDigits(raw).trim();
    if (normalized.isEmpty) return null;
    final uriMatch = RegExp(r'(?:https?://|natlu://)\S+').firstMatch(normalized);
    if (uriMatch != null) {
      final uri = Uri.tryParse(uriMatch.group(0)!);
      if (uri != null) {
        final extracted = MaglisLinkService.extractRoomCode(uri);
        if (extracted != null) return extracted;
      }
    }
    final exactFive = RegExp(r'(?<!\d)(\d{5})(?!\d)').firstMatch(normalized);
    if (exactFive != null) return exactFive.group(1);
    final digitsOnly = normalized.replaceAll(RegExp(r'\D'), '');
    if (digitsOnly.length == 5) return digitsOnly;
    return null;
  }

  /// The invitation as it is sent to a chat: what, when, the link and the code.
  static String buildInviteText({
    required String code,
    required String title,
    String? timeLabel,
  }) {
    final l10n = appL10n;
    final clean = title.trim();
    final head = [
      if (clean.isNotEmpty && clean != l10n.appName) '📌 $clean\n',
      if (timeLabel != null && timeLabel.isNotEmpty) '🕔 $timeLabel\n',
    ].join();
    final body = l10n.meetingInviteMessage(
      MaglisLinkService.formatUrl(code),
      code,
    );
    return head.isEmpty ? body : '$head\n$body';
  }

  Future<void> load() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _displayName = (prefs.getString(_kDisplayName) ?? '').trim();
      _joinMuted = prefs.getBool(_kJoinMuted) ?? false;
      _joinWithCamera = prefs.getBool(_kJoinWithCamera) ?? true;
      final savedPmi = (prefs.getString(_kPmi) ?? '').trim();
      if (savedPmi.length == 5) {
        _personalMeetingId = savedPmi;
      } else {
        _personalMeetingId = generateRoomCode();
        await prefs.setString(_kPmi, _personalMeetingId);
      }

      final rawHistory = prefs.getString(_kHistory);
      if (rawHistory != null && rawHistory.isNotEmpty) {
        final list = jsonDecode(rawHistory) as List;
        _history = [
          for (final item in list)
            if (item is Map<String, dynamic>)
              ?MeetingHistoryItem.fromJson(item),
        ];
      }

      final rawSchedules = prefs.getString(_kSchedules);
      if (rawSchedules != null && rawSchedules.isNotEmpty) {
        final list = jsonDecode(rawSchedules) as List;
        _schedules = [
          for (final item in list)
            if (item is Map<String, dynamic>)
              ?MeetingScheduleItem.fromJson(item),
        ];
      }
    } catch (_) {
      if (_personalMeetingId.length != 5) {
        _personalMeetingId = generateRoomCode();
      }
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  Future<void> setDisplayName(String name) async {
    final trimmed = name.trim();
    if (_displayName == trimmed) return;
    _displayName = trimmed;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kDisplayName, _displayName);
    } catch (_) {}
  }

  Future<void> setJoinMuted(bool value) async {
    if (_joinMuted == value) return;
    _joinMuted = value;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setBool(_kJoinMuted, value);
    } catch (_) {}
  }

  Future<void> setJoinWithCamera(bool value) async {
    if (_joinWithCamera == value) return;
    _joinWithCamera = value;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance())
          .setBool(_kJoinWithCamera, value);
    } catch (_) {}
  }

  Future<void> recordMeeting({
    required String code,
    required String title,
    required bool isHost,
  }) async {
    final cleanCode = QuranTypography.toWesternDigits(code).trim();
    if (cleanCode.length != 5) return;
    final cleanTitle =
        title.trim().isNotEmpty ? title.trim() : appL10n.appName;
    _history.removeWhere((h) => h.code == cleanCode);
    _history.insert(
      0,
      MeetingHistoryItem(
        code: cleanCode,
        title: cleanTitle,
        isHost: isHost,
        joinedAt: DateTime.now(),
      ),
    );
    if (_history.length > _maxHistory) {
      _history = _history.sublist(0, _maxHistory);
    }
    notifyListeners();
    await _saveHistory();
  }

  Future<void> deleteHistory(String code) async {
    _history.removeWhere((h) => h.code == code);
    notifyListeners();
    await _saveHistory();
  }

  Future<void> clearHistory() async {
    _history.clear();
    notifyListeners();
    await _saveHistory();
  }

  Future<void> addSchedule(MeetingScheduleItem item) async {
    _schedules.removeWhere((s) => s.code == item.code);
    _schedules.insert(0, item);
    _schedules.sort((a, b) =>
        (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
    notifyListeners();
    await _saveSchedules();
  }

  Future<void> deleteSchedule(String code) async {
    _schedules.removeWhere((s) => s.code == code);
    notifyListeners();
    await _saveSchedules();
  }

  Future<void> _saveHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _kHistory,
        jsonEncode([for (final h in _history) h.toJson()]),
      );
    } catch (_) {}
  }

  Future<void> _saveSchedules() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _kSchedules,
        jsonEncode([for (final s in _schedules) s.toJson()]),
      );
    } catch (_) {}
  }
}
