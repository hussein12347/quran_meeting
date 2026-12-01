import 'package:flutter/material.dart';
import 'package:quran_meeting/schedule/models/schedule_meeting.dart';
import 'package:quran_meeting/schedule/models/scheduled_meeting.dart';
import 'package:quran_meeting/schedule/views/widgets/schedule_card.dart';
import 'package:quran_meeting/schedule/views/widgets/schedule_header.dart';
import 'package:quran_meeting/schedule/views/widgets/scheduled_meetings_list.dart';
import 'package:quran_meeting/schedule/views/widgets/upcoming_meetings_header.dart';

class ScheduleDesktopLayout extends StatelessWidget {
  const ScheduleDesktopLayout({
    super.key,
    required this.meetings,
    required this.onMeetingCreate,
    this.onJoinByCode,
    this.onMeetingTap,
    this.onShareLink,
    this.onToggleNotification,
    this.onMeetingEdit,
    this.onMeetingDelete,
    this.isLoading = false,
  });

  final List<ScheduledMeeting> meetings;
  final ValueChanged<MeetingSchedule> onMeetingCreate;
  final VoidCallback? onJoinByCode;
  final ValueChanged<ScheduledMeeting>? onMeetingTap;
  final ValueChanged<ScheduledMeeting>? onShareLink;
  final ValueChanged<ScheduledMeeting>? onToggleNotification;
  final ValueChanged<ScheduledMeeting>? onMeetingEdit;
  final ValueChanged<ScheduledMeeting>? onMeetingDelete;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScheduleHeader(onJoinByCode: onJoinByCode),
          const SizedBox(height: 24),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: SingleChildScrollView(
                    child: ScheduleCard(
                      onMeetingCreate: onMeetingCreate,
                      isLoading: isLoading,
                    ),
                  ),
                ),
                const SizedBox(width: 24),
                Expanded(
                  flex: 7,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      UpcomingMeetingsHeader(count: meetings.length),
                      const SizedBox(height: 12),
                      Expanded(
                        child: ScheduledMeetingsList(
                          meetings: meetings,
                          onTap: onMeetingTap,
                          onShareLink: onShareLink,
                          onToggleNotification: onToggleNotification,
                          onEdit: onMeetingEdit,
                          onDelete: onMeetingDelete,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
