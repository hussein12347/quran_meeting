import 'package:flutter/material.dart';
import 'package:quran_meeting/generated/l10n.dart';

class UpcomingMeetingsHeader extends StatelessWidget {
  const UpcomingMeetingsHeader({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          s.upcomingMeetings,
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          s.meetingsCount(count),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
          ),
        ),
      ],
    );
  }
}

