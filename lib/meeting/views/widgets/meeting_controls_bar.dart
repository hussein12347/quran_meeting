import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:quran_meeting/core/widgets/app_svg_icon.dart';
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
    this.onOpenTeacherAssistant,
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
  final VoidCallback? onOpenTeacherAssistant;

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
      decoration: BoxDecoration(
        color: const Color(0xFF0E1014),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
        ),
      ),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF171C26),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ControlButton(
                  svgAsset: isMicOff ? AppIcons.micOff : AppIcons.micOn,
                  tooltip: isMicOff ? s.micOn : s.micOff,
                  isActive: !isMicOff,
                  isDanger: isMicOff,
                  onPressed: onToggleMic,
                ),
                const SizedBox(width: 8),
                _ControlButton(
                  svgAsset: videoEnabled
                      ? AppIcons.cameraOn
                      : AppIcons.cameraOff,
                  tooltip: videoEnabled ? s.cameraOff : s.cameraOn,
                  isActive: videoEnabled,
                  isDanger: !videoEnabled,
                  onPressed: onToggleCamera,
                ),
                if (_isMobilePlatform && videoEnabled) ...[
                  const SizedBox(width: 8),
                  _ControlButton(
                    icon: Icons.cameraswitch_rounded,
                    tooltip: s.flipCamera,
                    onPressed: onFlipCamera,
                  ),
                ],
                const SizedBox(width: 8),
                _ControlButton(
                  svgAsset: isScreenSharing
                      ? AppIcons.screenShareStop
                      : AppIcons.screenShare,
                  tooltip: isScreenSharing ? s.stopScreenShare : s.screenShare,
                  isActive: isScreenSharing,
                  onPressed: onToggleScreenShare,
                ),
                const SizedBox(width: 8),
                Badge(
                  isLabelVisible: unreadChatCount > 0,
                  label: Text('$unreadChatCount'),
                  child: _ControlButton(
                    svgAsset: AppIcons.chatBubble,
                    tooltip: s.chat,
                    onPressed: onToggleChat,
                  ),
                ),
                const SizedBox(width: 8),
                _ControlButton(
                  svgAsset: AppIcons.participants,
                  tooltip: s.participants,
                  onPressed: onToggleParticipants,
                ),
                const SizedBox(width: 8),
                _ControlButton(
                  icon: Icons.tune_rounded,
                  tooltip: s.devices,
                  onPressed: onOpenDevices,
                ),
                if (isHost && onOpenTeacherAssistant != null) ...[
                  const SizedBox(width: 8),
                  _ControlButton(
                    svgAsset: AppIcons.quranLogo,
                    tooltip: 'مساعد المعلم القرآني',
                    isActive: true,
                    onPressed: onOpenTeacherAssistant!,
                  ),
                ],
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: isHost ? onEndForAll : onLeave,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                  ),
                  icon: const AppSvgIcon(
                    AppIcons.endCall,
                    size: 19,
                    color: Colors.white,
                  ),
                  label: Text(
                    isHost ? s.endMeeting : s.leaveMeeting,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    this.icon,
    this.svgAsset,
    required this.tooltip,
    required this.onPressed,
    this.isActive = false,
    this.isDanger = false,
  }) : assert(icon != null || svgAsset != null);

  final IconData? icon;
  final String? svgAsset;
  final String tooltip;
  final VoidCallback onPressed;
  final bool isActive;
  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final background = isDanger
        ? const Color(0xFFEF4444).withValues(alpha: 0.18)
        : (isActive
              ? colorScheme.primary.withValues(alpha: 0.92)
              : const Color(0xFF232A36));
    final foreground = isDanger ? const Color(0xFFFCA5A5) : Colors.white;

    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(22),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: svgAsset != null
                  ? AppSvgIcon(svgAsset!, size: 20, color: foreground)
                  : Icon(icon, color: foreground, size: 20),
            ),
          ),
        ),
      ),
    );
  }
}
