import 'package:flutter/material.dart';
import 'package:quran_meeting/features/schedule/data/models/scheduled_meeting_item_model.dart';
import 'package:quran_meeting/features/schedule/presentation/views/widgets/scheduled_meeting_card.dart';
import 'package:quran_meeting/generated/l10n.dart';

class ScheduledMeetingsList extends StatelessWidget {
  const ScheduledMeetingsList({
    super.key,
    required this.meetings,
    this.onTap,
    this.onShareLink,
    this.onToggleNotification,
    this.onEdit,
    this.onDelete,
    this.shrinkWrap = false,
    this.physics,
  });

  final List<ScheduledMeetingItemModel> meetings;
  final ValueChanged<ScheduledMeetingItemModel>? onTap;
  final ValueChanged<ScheduledMeetingItemModel>? onShareLink;
  final ValueChanged<ScheduledMeetingItemModel>? onToggleNotification;
  final ValueChanged<ScheduledMeetingItemModel>? onEdit;
  final ValueChanged<ScheduledMeetingItemModel>? onDelete;
  final bool shrinkWrap;
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);

    if (meetings.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Text(
            s.noMeetings,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: shrinkWrap,
      physics: physics,
      itemCount: meetings.length,
      separatorBuilder: (context, index) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final meeting = meetings[index];
        return ScheduledMeetingCard(
          meeting: meeting,
          onTap: onTap != null ? () => onTap!(meeting) : null,
          onShareLink: onShareLink != null ? () => onShareLink!(meeting) : null,
          onToggleNotification: onToggleNotification != null
              ? () => onToggleNotification!(meeting)
              : null,
          onEdit: onEdit != null ? () => onEdit!(meeting) : null,
          onDelete: onDelete != null ? () => onDelete!(meeting) : null,
        );
      },
    );
  }
}

