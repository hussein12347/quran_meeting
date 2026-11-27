import 'dart:convert';
import 'dart:math';

import 'package:quran_meeting/core/utiles/const/const.dart';
import 'package:quran_meeting/features/schedule/data/models/schedule_meeting_model.dart';

class ScheduledMeetingItemModel {
  const ScheduledMeetingItemModel({
    required this.id,
    required this.title,
    required this.schedule,
    this.roomPassword = '',
    this.isHost = true,
    this.notificationsEnabled = true,
    this.createdAt,
  });

  final String id;
  final String title;
  final ScheduleMeetingModel schedule;
  final String roomPassword;
  final bool isHost;
  final bool notificationsEnabled;
  final DateTime? createdAt;

  static String generateRoomPassword() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    final random = Random.secure();
    return List.generate(16, (_) => chars[random.nextInt(chars.length)]).join();
  }

  String get effectivePassword =>
      roomPassword.length >= 6 ? roomPassword : 'qm_${id}_secret';

  String toShareCode() {
    final payload = <String, dynamic>{
      'id': id,
      'title': title,
      'pw': effectivePassword,
      'type': schedule.type.name,
      if (schedule.date != null) 'date': schedule.date!.toIso8601String(),
      if (schedule.time != null)
        'time': ScheduleMeetingModel.encodeTime(schedule.time!),
      if (schedule.encodedRecurringSchedule != null)
        'rec': schedule.encodedRecurringSchedule,
    };
    final encoded = base64Url
        .encode(utf8.encode(jsonEncode(payload)))
        .replaceAll('=', '');
    return 'QM:$encoded';
  }

  Uri toShareWebUri() {
    final code = toShareCode().substring(3);
    final base = Uri.parse(kShareWebBaseUrl);
    return base.replace(queryParameters: {'data': code});
  }

  Uri toShareUri() {
    final code = toShareCode().substring(3);
    return Uri(
      scheme: 'quranmeeting',
      host: 'meeting',
      queryParameters: {'data': code},
    );
  }

  String _formatScheduleSummary() {
    if (schedule.isOneTime) {
      final d = schedule.date;
      final t = schedule.time;
      final dateStr = d != null
          ? '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}'
          : '';
      final timeStr = t != null ? ScheduleMeetingModel.encodeTime(t) : '';
      return 'لمرة واحدة ($dateStr • $timeStr)';
    }

    const dayNames = {
      DateTime.sunday: 'الأحد',
      DateTime.monday: 'الاثنين',
      DateTime.tuesday: 'الثلاثاء',
      DateTime.wednesday: 'الأربعاء',
      DateTime.thursday: 'الخميس',
      DateTime.friday: 'الجمعة',
      DateTime.saturday: 'السبت',
    };
    final parts = schedule.recurringSchedule.entries
        .map((e) {
          final day = dayNames[e.key] ?? '${e.key}';
          final times = e.value.map(ScheduleMeetingModel.encodeTime).join('، ');
          return '$day ($times)';
        })
        .join(' • ');
    return 'متكرر: $parts';
  }

  String toShareText() {
    final webLink = toShareWebUri().toString();
    final code = toShareCode();
    final scheduleSummary = _formatScheduleSummary();
    return '''📖 دعوة لاجتماع: $title
📅 الموعد: $scheduleSummary

🔗 اضغط على الرابط للانضمام وحفظ الموعد في التطبيق:
$webLink

🔑 أو انسخ الكود التالي وألصقه في (انضمام بكود) داخل التطبيق:
$code''';
  }

  static ScheduledMeetingItemModel? tryFromShareInput(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    // 1) Try finding a quranmeeting:// or https://...?data=... link in the text
    final uriMatch = RegExp(r'(?:quranmeeting|https?)://[^\s]+')
        .firstMatch(trimmed);
    if (uriMatch != null) {
      final parsed = Uri.tryParse(uriMatch.group(0)!);
      if (parsed != null) {
        final fromUri = tryFromShareUri(parsed);
        if (fromUri != null) return fromUri;
      }
    }

    // 2) Try finding a QM:<code> token anywhere in the pasted text
    final codeMatch = RegExp(r'QM:([A-Za-z0-9\-_=]+)').firstMatch(trimmed);
    if (codeMatch != null) {
      return _decodePayload(codeMatch.group(1)!);
    }

    // 3) Fallback: treat the whole trimmed string as raw base64url payload
    return _decodePayload(trimmed);
  }

  static ScheduledMeetingItemModel? tryFromShareUri(Uri uri) {
    final isCustomScheme =
        uri.scheme == 'quranmeeting' && uri.host == 'meeting';
    final isHttpsScheme =
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.queryParameters.containsKey('data');
    if (!isCustomScheme && !isHttpsScheme) return null;

    final dataParam = uri.queryParameters['data'];
    if (dataParam == null || dataParam.isEmpty) return null;
    return _decodePayload(dataParam);
  }

  static ScheduledMeetingItemModel? _decodePayload(String rawData) {
    try {
      final normalized = base64Url.normalize(rawData.trim());
      final jsonMap = jsonDecode(
        utf8.decode(base64Url.decode(normalized)),
      ) as Map<String, dynamic>;

      final id = jsonMap['id'] as String?;
      final title = jsonMap['title'] as String? ?? '';
      final pw = jsonMap['pw'] as String? ?? '';
      final typeName = jsonMap['type'] as String? ?? 'oneTime';
      if (id == null || id.isEmpty) return null;

      final type = MeetingScheduleType.values.firstWhere(
        (e) => e.name == typeName,
        orElse: () => MeetingScheduleType.oneTime,
      );
      final dateRaw = jsonMap['date'] as String?;
      final timeRaw = jsonMap['time'] as String?;
      final recRaw = jsonMap['rec'] as String?;

      return ScheduledMeetingItemModel(
        id: id,
        title: title,
        roomPassword: pw,
        isHost: false,
        notificationsEnabled: true,
        createdAt: DateTime.now(),
        schedule: ScheduleMeetingModel(
          type: type,
          date: dateRaw != null ? DateTime.tryParse(dateRaw) : null,
          time: timeRaw != null
              ? ScheduleMeetingModel.decodeTime(timeRaw)
              : null,
          recurringSchedule: ScheduleMeetingModel.decodeRecurringSchedule(
            recRaw,
          ),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  factory ScheduledMeetingItemModel.fromMap(Map<String, Object?> map) {
    final typeName = map[kMeetingTypeColumn] as String? ?? 'oneTime';
    final type = MeetingScheduleType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => MeetingScheduleType.oneTime,
    );

    final dateRaw = map[kMeetingDateColumn] as String?;
    final timeRaw = map[kMeetingTimeColumn] as String?;
    final recurringRaw = map[kMeetingRecurringColumn] as String?;
    final notificationsRaw = map[kMeetingNotificationsEnabledColumn] as int?;
    final passwordRaw = map[kMeetingRoomPasswordColumn] as String? ?? '';
    final isHostRaw = map[kMeetingIsHostColumn] as int?;
    final createdAtRaw = map[kMeetingCreatedAtColumn] as String?;

    return ScheduledMeetingItemModel(
      id: map[kMeetingIdColumn] as String,
      title: map[kMeetingTitleColumn] as String? ?? '',
      roomPassword: passwordRaw,
      isHost: (isHostRaw ?? 1) == 1,
      notificationsEnabled: (notificationsRaw ?? 1) == 1,
      createdAt: createdAtRaw != null ? DateTime.tryParse(createdAtRaw) : null,
      schedule: ScheduleMeetingModel(
        type: type,
        date: dateRaw != null ? DateTime.tryParse(dateRaw) : null,
        time: timeRaw != null ? ScheduleMeetingModel.decodeTime(timeRaw) : null,
        recurringSchedule: ScheduleMeetingModel.decodeRecurringSchedule(
          recurringRaw,
        ),
      ),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      kMeetingIdColumn: id,
      kMeetingTitleColumn: title,
      kMeetingTypeColumn: schedule.type.name,
      kMeetingDateColumn: schedule.date?.toIso8601String(),
      kMeetingTimeColumn: schedule.time != null
          ? ScheduleMeetingModel.encodeTime(schedule.time!)
          : null,
      kMeetingRecurringColumn: schedule.encodedRecurringSchedule,
      kMeetingNotificationsEnabledColumn: notificationsEnabled ? 1 : 0,
      kMeetingRoomPasswordColumn: effectivePassword,
      kMeetingIsHostColumn: isHost ? 1 : 0,
      kMeetingCreatedAtColumn: (createdAt ?? DateTime.now()).toIso8601String(),
    };
  }

  ScheduledMeetingItemModel copyWith({
    String? id,
    String? title,
    ScheduleMeetingModel? schedule,
    String? roomPassword,
    bool? isHost,
    bool? notificationsEnabled,
    DateTime? createdAt,
  }) {
    return ScheduledMeetingItemModel(
      id: id ?? this.id,
      title: title ?? this.title,
      schedule: schedule ?? this.schedule,
      roomPassword: roomPassword ?? this.roomPassword,
      isHost: isHost ?? this.isHost,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
