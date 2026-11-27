import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:quran_meeting/features/meeting/presentation/manger/cubit/meeting_cubit.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/participant_video_tile.dart';
import 'package:quran_meeting/generated/l10n.dart';

/// Meeting stage: a grid of cameras, any number of simultaneous screen
/// shares the user can switch between, and a focused view (a share or one
/// camera) with a thumbnail rail for everything else.
class MeetingVideoGrid extends StatelessWidget {
  const MeetingVideoGrid({
    super.key,
    required this.participants,
    required this.localRenderer,
    required this.remoteRenderers,
    required this.screenRenderers,
    required this.activeShares,
    required this.focus,
    required this.onFocusShare,
    required this.onFocusParticipant,
    required this.onClearFocus,
  });

  final List<ParticipantInfo> participants;
  final RTCVideoRenderer localRenderer;
  final Map<String, RTCVideoRenderer> remoteRenderers;
  final Map<String, RTCVideoRenderer> screenRenderers;
  final List<ScreenShareInfo> activeShares;
  final MeetingFocus? focus;
  final ValueChanged<String> onFocusShare;
  final ValueChanged<String> onFocusParticipant;
  final VoidCallback onClearFocus;

  String _nameOf(String participantId) {
    final participant =
        participants.where((p) => p.id == participantId).firstOrNull;
    final name = participant?.displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    return participantId.substring(0, participantId.length.clamp(0, 6));
  }

  RTCVideoRenderer? _cameraRendererOf(String participantId) {
    final participant =
        participants.where((p) => p.id == participantId).firstOrNull;
    if (participant == null) return null;
    return participant.isSelf ? localRenderer : remoteRenderers[participantId];
  }

  @override
  Widget build(BuildContext context) {
    final visibleShares = activeShares
        .where((info) => screenRenderers[info.participantId]?.srcObject != null)
        .toList();

    // Resolve what the stage shows.
    ScreenShareInfo? stageShare;
    ParticipantInfo? stageCamera;
    final currentFocus = focus;
    if (currentFocus != null &&
        currentFocus.kind == MeetingFocusKind.share &&
        visibleShares.any((i) => i.participantId == currentFocus.participantId)) {
      stageShare = visibleShares
          .firstWhere((i) => i.participantId == currentFocus.participantId);
    } else if (currentFocus != null &&
        currentFocus.kind == MeetingFocusKind.camera &&
        participants.any((p) => p.id == currentFocus.participantId)) {
      stageCamera =
          participants.firstWhere((p) => p.id == currentFocus.participantId);
    } else if (visibleShares.isNotEmpty) {
      stageShare = visibleShares.first;
    }

    if (stageShare == null && stageCamera == null) {
      return _cameraGrid(context, participants);
    }

    final isExplicitFocus = currentFocus != null;

    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: stageShare != null
                ? _ShareStage(
                    key: ValueKey('share-${stageShare.participantId}'),
                    renderer: screenRenderers[stageShare.participantId]!,
                    label: _sharerLabel(context, stageShare.participantId),
                    paused: stageShare.paused,
                    onClose: isExplicitFocus ? onClearFocus : null,
                  )
                : _CameraStage(
                    key: ValueKey('camera-${stageCamera!.id}'),
                    participant: stageCamera,
                    renderer: _cameraRendererOf(stageCamera.id),
                    onClose: isExplicitFocus ? onClearFocus : null,
                  ),
          ),
        ),
        if (visibleShares.length > 1)
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: visibleShares.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final info = visibleShares[index];
                final selected =
                    stageShare?.participantId == info.participantId;
                return ChoiceChip(
                  selected: selected,
                  onSelected: (_) => onFocusShare(info.participantId),
                  avatar: Icon(
                    info.paused
                        ? Icons.pause_circle_outline_rounded
                        : Icons.screen_share_rounded,
                    size: 16,
                    color: selected ? Colors.white : Colors.greenAccent,
                  ),
                  label: Text(_nameOf(info.participantId)),
                  selectedColor: Theme.of(context).colorScheme.primary,
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : Colors.white70,
                    fontSize: 12,
                  ),
                  backgroundColor: const Color(0xFF2B303A),
                  side: BorderSide.none,
                );
              },
            ),
          ),
        _CameraRail(
          participants: participants,
          except: stageCamera?.id,
          cameraRendererOf: _cameraRendererOf,
          onFocusParticipant: onFocusParticipant,
        ),
      ],
    );
  }

  String _sharerLabel(BuildContext context, String participantId) {
    final s = S.of(context);
    final participant =
        participants.where((p) => p.id == participantId).firstOrNull;
    final name = _nameOf(participantId);
    return participant?.isSelf == true ? '$name (${s.youLabel})' : name;
  }

  Widget _cameraGrid(BuildContext context, List<ParticipantInfo> items) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final crossAxisCount = width < 600
            ? (items.length <= 1 ? 1 : 2)
            : width < 1000
                ? (items.length <= 2 ? 2 : 3)
                : (items.length <= 2
                    ? 2
                    : items.length <= 6
                        ? 3
                        : 4);

        return GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: width < 600 ? 0.85 : 16 / 10,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final p = items[index];
            final renderer = _cameraRendererOf(p.id);
            return ParticipantVideoTile(
              participant: p,
              renderer: renderer,
              onTap: () => onFocusParticipant(p.id),
            );
          },
        );
      },
    );
  }
}

class _ShareStage extends StatelessWidget {
  const _ShareStage({
    super.key,
    required this.renderer,
    required this.label,
    required this.paused,
    this.onClose,
  });

  final RTCVideoRenderer renderer;
  final String label;
  final bool paused;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Container(
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.7),
          width: 1.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RTCVideoView(
            renderer,
            objectFit:
                RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
          ),
          if (paused)
            Container(
              color: Colors.black.withValues(alpha: 0.55),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.pause_circle_outline_rounded,
                      color: Colors.white70,
                      size: 42,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      s.sharePaused,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Positioned(
            left: 12,
            top: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.screen_share_rounded,
                    size: 15,
                    color: Colors.greenAccent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (onClose != null)
            Positioned(
              right: 8,
              top: 8,
              child: Tooltip(
                message: s.showAll,
                child: Material(
                  color: Colors.black.withValues(alpha: 0.55),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onClose,
                    child: const Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(
                        Icons.close_fullscreen_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CameraStage extends StatelessWidget {
  const _CameraStage({
    super.key,
    required this.participant,
    required this.renderer,
    this.onClose,
  });

  final ParticipantInfo participant;
  final RTCVideoRenderer? renderer;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ParticipantVideoTile(participant: participant, renderer: renderer),
        if (onClose != null)
          Positioned(
            right: 8,
            top: 8,
            child: Tooltip(
              message: S.of(context).showAll,
              child: Material(
                color: Colors.black.withValues(alpha: 0.55),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onClose,
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(
                      Icons.close_fullscreen_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CameraRail extends StatelessWidget {
  const _CameraRail({
    required this.participants,
    required this.cameraRendererOf,
    required this.onFocusParticipant,
    this.except,
  });

  final List<ParticipantInfo> participants;
  final RTCVideoRenderer? Function(String participantId) cameraRendererOf;
  final ValueChanged<String> onFocusParticipant;
  final String? except;

  @override
  Widget build(BuildContext context) {
    final items = participants.where((p) => p.id != except).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 108,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final p = items[index];
          return SizedBox(
            width: 150,
            child: ParticipantVideoTile(
              participant: p,
              renderer: cameraRendererOf(p.id),
              compact: true,
              onTap: () => onFocusParticipant(p.id),
            ),
          );
        },
      ),
    );
  }
}
