import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:quran_meeting/core/widgets/app_svg_icon.dart';
import 'package:quran_meeting/generated/l10n.dart';

class ParticipantVideoTile extends StatelessWidget {
  const ParticipantVideoTile({
    super.key,
    required this.participant,
    required this.renderer,
    this.compact = false,
    this.onTap,
  });

  final ParticipantInfo participant;
  final RTCVideoRenderer? renderer;

  /// Smaller avatar and labels for the thumbnail rail.
  final bool compact;

  /// Tapping the tile, usually to focus it.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final displayName = participant.displayName?.trim().isNotEmpty == true
        ? participant.displayName!
        : participant.id.substring(0, participant.id.length.clamp(0, 6));
    final initial = displayName.isNotEmpty ? displayName[0].toUpperCase() : '?';
    final isMuted = !participant.audioEnabled || participant.audioMuted;
    final showVideo =
        participant.videoEnabled &&
        renderer != null &&
        renderer!.srcObject != null;

    final tile = Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E2229),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: participant.isSelf
              ? colorScheme.primary.withValues(alpha: 0.65)
              : Colors.white.withValues(alpha: 0.08),
          width: participant.isSelf ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (showVideo)
            RTCVideoView(
              renderer!,
              mirror: participant.isSelf,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            )
          else ...[
            if (!participant.isSelf &&
                renderer != null &&
                renderer!.srcObject != null)
              SizedBox(
                width: 1,
                height: 1,
                child: Opacity(opacity: 0, child: RTCVideoView(renderer!)),
              ),
            Center(
              child: CircleAvatar(
                radius: compact ? 20 : 34,
                backgroundColor: colorScheme.primary.withValues(alpha: 0.25),
                child: Text(
                  initial,
                  style:
                      (compact
                              ? theme.textTheme.titleMedium
                              : theme.textTheme.headlineMedium)
                          ?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                ),
              ),
            ),
          ],
          Positioned(
            left: compact ? 6 : 10,
            right: compact ? 6 : 10,
            bottom: compact ? 6 : 10,
            child: Row(
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (participant.isHost) ...[
                          Icon(
                            Icons.star_rounded,
                            size: 14,
                            color: Colors.amber.shade300,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Flexible(
                          child: Text(
                            participant.isSelf
                                ? '$displayName (${s.youLabel})'
                                : displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: isMuted
                        ? const Color(0xFFEF4444).withValues(alpha: 0.88)
                        : Colors.black.withValues(alpha: 0.55),
                    shape: BoxShape.circle,
                  ),
                  child: AppSvgIcon(
                    isMuted ? AppIcons.micOff : AppIcons.micOn,
                    size: 15,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return tile;
    return GestureDetector(onTap: onTap, child: tile);
  }
}
