import 'package:flutter/material.dart';
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:quran_meeting/core/widgets/app_svg_icon.dart';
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
        ? const Color(0xFF34D399)
        : (isReconnecting ? const Color(0xFFFBBF24) : const Color(0xFFF87171));
    final statusText = isReconnecting
        ? s.reconnectingStatus
        : '$participantCount ${s.participants}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF131720),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const AppSvgIcon(
              AppIcons.quranLogo,
              size: 20,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 12),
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
                const SizedBox(height: 3),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: statusColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (!isReconnecting) ...[
                        AppSvgIcon(
                          AppIcons.participants,
                          size: 13,
                          color: Colors.white70,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        statusText,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: isReconnecting ? statusColor : Colors.white70,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (onOpenLogs != null) ...[
            IconButton(
              tooltip: s.connectionLog,
              onPressed: onOpenLogs,
              style: IconButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: 0.07),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              icon: const Icon(
                Icons.terminal_rounded,
                color: Colors.white70,
                size: 20,
              ),
            ),
            const SizedBox(width: 8),
          ],
          IconButton(
            tooltip: s.shareLink,
            onPressed: onShareLink,
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.1),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
            icon: const AppSvgIcon(
              AppIcons.shareLink,
              size: 19,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}
