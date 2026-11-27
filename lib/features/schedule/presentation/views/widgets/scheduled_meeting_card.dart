import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:quran_meeting/features/schedule/data/models/schedule_meeting_model.dart';
import 'package:quran_meeting/features/schedule/data/models/scheduled_meeting_item_model.dart';
import 'package:quran_meeting/generated/l10n.dart';

class ScheduledMeetingCard extends StatelessWidget {
  const ScheduledMeetingCard({
    super.key,
    required this.meeting,
    this.onTap,
    this.onShareLink,
    this.onToggleNotification,
    this.onEdit,
    this.onDelete,
  });

  final ScheduledMeetingItemModel meeting;
  final VoidCallback? onTap;
  final VoidCallback? onShareLink;
  final VoidCallback? onToggleNotification;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  String _weekdayLabel(S s, int weekday) {
    return switch (weekday) {
      DateTime.sunday => s.sunday,
      DateTime.monday => s.monday,
      DateTime.tuesday => s.tuesday,
      DateTime.wednesday => s.wednesday,
      DateTime.thursday => s.thursday,
      DateTime.friday => s.friday,
      DateTime.saturday => s.saturday,
      _ => '',
    };
  }

  String _buildSubtitle(BuildContext context, S s) {
    final schedule = meeting.schedule;
    final locale = Localizations.localeOf(context).languageCode;

    if (schedule.isOneTime) {
      final date = schedule.date;
      final time = schedule.time;
      final parts = <String>[
        if (date != null) DateFormat('EEEE، d MMMM', locale).format(date),
        if (time != null) time.format(context),
      ];
      return parts.join(' • ');
    }

    final entries = schedule.recurringSchedule.entries
        .where((e) => e.value.isNotEmpty)
        .map((e) {
          final dayName = _weekdayLabel(s, e.key);
          final timesText = e.value.map((t) => t.format(context)).join(' / ');
          return '$dayName $timesText';
        })
        .toList();

    return entries.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isOneTime = meeting.schedule.type == MeetingScheduleType.oneTime;

    final badgeBackgroundColor = isOneTime
        ? colorScheme.primary.withValues(alpha: isDark ? 0.22 : 0.12)
        : Colors.amber.withValues(alpha: isDark ? 0.22 : 0.2);

    final badgeTextColor = isOneTime
        ? colorScheme.primary
        : (isDark ? Colors.amber.shade200 : Colors.amber.shade900);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(
                alpha: isDark ? 0.25 : 0.45,
              ),
            ),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: badgeBackgroundColor,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            isOneTime ? s.oneTime : s.recurring,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: badgeTextColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  meeting.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (!meeting.notificationsEnabled) ...[
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.notifications_off_outlined,
                                  size: 16,
                                  color: colorScheme.onSurface.withValues(
                                    alpha: 0.45,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          isOneTime
                              ? Icons.calendar_today_outlined
                              : Icons.event_repeat_rounded,
                          size: 16,
                          color: colorScheme.onSurface.withValues(alpha: 0.6),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _buildSubtitle(context, s),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.68,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (onTap != null ||
                  onShareLink != null ||
                  onToggleNotification != null ||
                  onEdit != null ||
                  onDelete != null) ...[
                const SizedBox(width: 4),
                PopupMenuButton<String>(
                  icon: Icon(
                    Icons.more_vert_rounded,
                    color: colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  onSelected: (value) {
                    switch (value) {
                      case 'join':
                        onTap?.call();
                      case 'share':
                        onShareLink?.call();
                      case 'toggle_notification':
                        onToggleNotification?.call();
                      case 'edit':
                        onEdit?.call();
                      case 'delete':
                        onDelete?.call();
                    }
                  },
                  itemBuilder: (context) => [
                    if (onTap != null)
                      PopupMenuItem<String>(
                        value: 'join',
                        child: Row(
                          children: [
                            Icon(
                              Icons.videocam_outlined,
                              size: 20,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 10),
                            Text(s.joinMeeting),
                          ],
                        ),
                      ),
                    if (onShareLink != null)
                      PopupMenuItem<String>(
                        value: 'share',
                        child: Row(
                          children: [
                            Icon(
                              Icons.share_outlined,
                              size: 20,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 10),
                            Text(s.shareLink),
                          ],
                        ),
                      ),
                    if (onToggleNotification != null)
                      PopupMenuItem<String>(
                        value: 'toggle_notification',
                        child: Row(
                          children: [
                            Icon(
                              meeting.notificationsEnabled
                                  ? Icons.notifications_off_outlined
                                  : Icons.notifications_active_outlined,
                              size: 20,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              meeting.notificationsEnabled
                                  ? s.disableNotifications
                                  : s.enableNotifications,
                            ),
                          ],
                        ),
                      ),
                    if (onEdit != null)
                      PopupMenuItem<String>(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(
                              Icons.edit_outlined,
                              size: 20,
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.8,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(s.edit),
                          ],
                        ),
                      ),
                    if (onDelete != null)
                      PopupMenuItem<String>(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              size: 20,
                              color: colorScheme.error,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              s.delete,
                              style: TextStyle(color: colorScheme.error),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

