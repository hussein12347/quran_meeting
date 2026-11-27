import 'package:flutter/material.dart';
import 'package:quran_meeting/features/schedule/data/models/schedule_meeting_model.dart';
import 'package:quran_meeting/features/schedule/data/models/scheduled_meeting_item_model.dart';
import 'package:quran_meeting/features/schedule/presentation/views/widgets/schedual_card.dart';
import 'package:quran_meeting/features/schedule/presentation/views/widgets/schedule_header.dart';
import 'package:quran_meeting/features/schedule/presentation/views/widgets/scheduled_meetings_list.dart';
import 'package:quran_meeting/features/schedule/presentation/views/widgets/upcoming_meetings_header.dart';

class ScheduleTabletLayout extends StatelessWidget {
  const ScheduleTabletLayout({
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

  final List<ScheduledMeetingItemModel> meetings;
  final ValueChanged<ScheduleMeetingModel> onMeetingCreate;
  final VoidCallback? onJoinByCode;
  final ValueChanged<ScheduledMeetingItemModel>? onMeetingTap;
  final ValueChanged<ScheduledMeetingItemModel>? onShareLink;
  final ValueChanged<ScheduledMeetingItemModel>? onToggleNotification;
  final ValueChanged<ScheduledMeetingItemModel>? onMeetingEdit;
  final ValueChanged<ScheduledMeetingItemModel>? onMeetingDelete;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScheduleHeader(onJoinByCode: onJoinByCode),
              const SizedBox(height: 20),
              ScheduleCard(
                onMeetingCreate: onMeetingCreate,
                isLoading: isLoading,
              ),
              const SizedBox(height: 26),
              UpcomingMeetingsHeader(count: meetings.length),
              const SizedBox(height: 12),
              ScheduledMeetingsList(
                meetings: meetings,
                onTap: onMeetingTap,
                onShareLink: onShareLink,
                onToggleNotification: onToggleNotification,
                onEdit: onMeetingEdit,
                onDelete: onMeetingDelete,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

