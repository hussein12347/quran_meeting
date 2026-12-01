import 'package:flutter/material.dart';
import 'package:quran_meeting/core/widgets/app_svg_icon.dart';
import 'package:quran_meeting/generated/l10n.dart';

class ScheduleHeader extends StatelessWidget {
  const ScheduleHeader({super.key, this.onJoinByCode});

  final VoidCallback? onJoinByCode;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 46,
          height: 46,
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: colorScheme.primary.withValues(alpha: 0.11),
            borderRadius: BorderRadius.circular(14),
          ),
          child: AppSvgIcon(
            AppIcons.calendarPlus,
            size: 22,
            color: colorScheme.primary,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.meetings,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                s.createOrFollowQuranMeetings,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ],
          ),
        ),
        if (onJoinByCode != null) ...[
          const SizedBox(width: 12),
          FilledButton.tonalIcon(
            onPressed: onJoinByCode,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: AppSvgIcon(
              AppIcons.joinCode,
              size: 18,
              color: Theme.of(context).primaryColor,
            ),
            label: Text(
              s.joinByCode,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: Theme.of(context).primaryColor,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
