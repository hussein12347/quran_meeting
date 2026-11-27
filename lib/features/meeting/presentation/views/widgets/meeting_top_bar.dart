import 'package:flutter/material.dart';
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:quran_meeting/generated/l10n.dart';

class MeetingTopBar extends StatelessWidget {
  const MeetingTopBar({
    super.key,
    required this.title,
    required this.participantCount,
    required this.connectionState,
    required this.onShareLink,
    this.onOpenLogs,
  });

  final String title;
  final int participantCount;
  final RoomConnectionState connectionState;
  final VoidCallback onShareLink;
  final VoidCallback? onOpenLogs;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final isConnected = connectionState == RoomConnectionState.connected;
    final isReconnecting =
        connectionState == RoomConnectionState.reconnecting ||
        connectionState == RoomConnectionState.connecting;
    final statusColor = isConnected
        ? Colors.greenAccent
        : (isReconnecting ? Colors.amber : Colors.redAccent);
    final statusText = isReconnecting
        ? s.reconnectingStatus
        : '$participantCount ${s.participants}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: const Color(0xFF14171C),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      statusText,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: isReconnecting ? Colors.amber : Colors.white70,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (onOpenLogs != null)
            IconButton(
              tooltip: s.connectionLog,
              onPressed: onOpenLogs,
              icon: const Icon(Icons.terminal_rounded, color: Colors.white70),
            ),
          IconButton(
            tooltip: s.shareLink,
            onPressed: onShareLink,
            icon: const Icon(Icons.share_rounded, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

