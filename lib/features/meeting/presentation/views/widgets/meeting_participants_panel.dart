import 'package:flutter/material.dart';
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:quran_meeting/generated/l10n.dart';

class MeetingParticipantsPanel extends StatelessWidget {
  const MeetingParticipantsPanel({
    super.key,
    required this.participants,
    this.onClose,
  });

  final List<ParticipantInfo> participants;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      color: theme.cardColor,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.people_outline_rounded, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  '${s.participants} (${participants.length})',
                  style: theme.textTheme.titleLarge?.copyWith(fontSize: 16),
                ),
                const Spacer(),
                if (onClose != null)
                  IconButton(
                    onPressed: onClose,
                    icon: const Icon(Icons.close_rounded),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(8),
              itemCount: participants.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (context, index) {
                final p = participants[index];
                final name = p.displayName?.trim().isNotEmpty == true
                    ? p.displayName!
                    : p.id.substring(0, p.id.length.clamp(0, 6));
                final isMuted = !p.audioEnabled || p.audioMuted;

                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: colorScheme.primary.withValues(
                      alpha: 0.15,
                    ),
                    child: Text(
                      name[0].toUpperCase(),
                      style: TextStyle(
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  title: Text(
                    p.isSelf ? '$name (${s.youLabel})' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: p.isHost ? Text(s.hostBadge) : null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                        size: 18,
                        color: isMuted
                            ? colorScheme.error
                            : colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        p.videoEnabled
                            ? Icons.videocam_rounded
                            : Icons.videocam_off_rounded,
                        size: 18,
                        color: p.videoEnabled
                            ? colorScheme.primary
                            : colorScheme.onSurface.withValues(alpha: 0.45),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

