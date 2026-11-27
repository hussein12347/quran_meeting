import 'package:flutter/material.dart';
import 'package:quran_meeting/generated/l10n.dart';

class ScheduleHeader extends StatelessWidget {
  const ScheduleHeader({super.key, this.onJoinByCode});

  final VoidCallback? onJoinByCode;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.meetings,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                s.createOrFollowQuranMeetings,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ],
          ),
        ),
        if (onJoinByCode != null) ...[
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: onJoinByCode,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.login_rounded, size: 18),
            label: Text(s.joinByCode),
          ),
        ],
      ],
    );
  }
}
