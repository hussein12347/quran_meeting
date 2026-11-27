import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:quran_meeting/generated/l10n.dart';

class MeetingControlsBar extends StatelessWidget {
  const MeetingControlsBar({
    super.key,
    required this.audioMuted,
    required this.audioEnabled,
    required this.videoEnabled,
    required this.isScreenSharing,
    required this.isHost,
    required this.unreadChatCount,
    required this.onToggleMic,
    required this.onToggleCamera,
    required this.onFlipCamera,
    required this.onToggleScreenShare,
    required this.onToggleChat,
    required this.onToggleParticipants,
    required this.onOpenDevices,
    required this.onLeave,
    required this.onEndForAll,
  });

  final bool audioMuted;
  final bool audioEnabled;
  final bool videoEnabled;
  final bool isScreenSharing;
  final bool isHost;
  final int unreadChatCount;
  final VoidCallback onToggleMic;
  final VoidCallback onToggleCamera;
  final VoidCallback onFlipCamera;
  final VoidCallback onToggleScreenShare;
  final VoidCallback onToggleChat;
  final VoidCallback onToggleParticipants;
  final VoidCallback onOpenDevices;
  final VoidCallback onLeave;
  final VoidCallback onEndForAll;

  bool get _isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final isMicOff = !audioEnabled || audioMuted;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      color: const Color(0xFF14171C),
      child: Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ControlButton(
                icon: isMicOff ? Icons.mic_off_rounded : Icons.mic_rounded,
                tooltip: isMicOff ? s.micOn : s.micOff,
                isActive: !isMicOff,
                isDanger: isMicOff,
                onPressed: onToggleMic,
              ),
              const SizedBox(width: 10),
              _ControlButton(
                icon: videoEnabled
                    ? Icons.videocam_rounded
                    : Icons.videocam_off_rounded,
                tooltip: videoEnabled ? s.cameraOff : s.cameraOn,
                isActive: videoEnabled,
                isDanger: !videoEnabled,
                onPressed: onToggleCamera,
              ),
              if (_isMobilePlatform && videoEnabled) ...[
                const SizedBox(width: 10),
                _ControlButton(
                  icon: Icons.cameraswitch_rounded,
                  tooltip: s.flipCamera,
                  onPressed: onFlipCamera,
                ),
              ],
              const SizedBox(width: 10),
              _ControlButton(
                icon: isScreenSharing
                    ? Icons.stop_screen_share_rounded
                    : Icons.screen_share_rounded,
                tooltip: isScreenSharing ? s.stopScreenShare : s.screenShare,
                isActive: isScreenSharing,
                onPressed: onToggleScreenShare,
              ),
              const SizedBox(width: 10),
              Badge(
                isLabelVisible: unreadChatCount > 0,
                label: Text('$unreadChatCount'),
                child: _ControlButton(
                  icon: Icons.chat_bubble_outline_rounded,
                  tooltip: s.chat,
                  onPressed: onToggleChat,
                ),
              ),
              const SizedBox(width: 10),
              _ControlButton(
                icon: Icons.people_outline_rounded,
                tooltip: s.participants,
                onPressed: onToggleParticipants,
              ),
              const SizedBox(width: 10),
              _ControlButton(
                icon: Icons.tune_rounded,
                tooltip: s.devices,
                onPressed: onOpenDevices,
              ),
              const SizedBox(width: 14),
              FilledButton.icon(
                onPressed: isHost ? onEndForAll : onLeave,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.red.shade600,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                ),
                icon: const Icon(Icons.call_end_rounded, size: 20),
                label: Text(isHost ? s.endMeeting : s.leaveMeeting),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.isActive = false,
    this.isDanger = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool isActive;
  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bgColor = isDanger
        ? Colors.red.shade700
        : (isActive ? colorScheme.primary : const Color(0xFF2B303A));

    return Tooltip(
      message: tooltip,
      child: Material(
        color: bgColor,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Icon(icon, color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }
}
