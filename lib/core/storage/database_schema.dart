/// SQLite schema names shared by the database service and the schedule module.
///
/// Kept byte-for-byte compatible with databases created by previous app
/// versions so existing users keep their scheduled meetings.
library;

// ignore_for_file: constant_identifier_names

const String meetingScheduleTable = 'meeting_schedule';
const String kMeetingIdColumn = 'id';
const String kMeetingTitleColumn = 'title';
const String kMeetingTypeColumn = 'type';
const String kMeetingDateColumn = 'date';
const String kMeetingTimeColumn = 'time';
const String kMeetingRecurringColumn = 'recurring_schedule';
const String kMeetingNotificationsEnabledColumn = 'notifications_enabled';
const String kMeetingRoomPasswordColumn = 'room_password';
const String kMeetingIsHostColumn = 'is_host';
const String kMeetingCreatedAtColumn = 'created_at';
