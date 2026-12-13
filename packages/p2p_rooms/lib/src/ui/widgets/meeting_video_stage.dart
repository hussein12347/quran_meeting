import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../models/participant_info.dart';
import '../../services/share_models.dart';
import '../meeting_models.dart';
import '../meeting_ui_config.dart';
import 'meeting_ui_scope.dart';

String _nameOf(ParticipantInfo p) => p.displayName?.trim().isNotEmpty == true
    ? p.displayName!.trim()
    : p.id.substring(0, p.id.length.clamp(0, 6));

/// One participant: camera when it is on, otherwise an avatar, with the
/// name, host / self markers and the microphone state.
class MeetingParticipantTile extends StatelessWidget {
  /// Creates a tile.
  const MeetingParticipantTile({
    super.key,
    required this.participant,
    this.compact = false,
    this.onTap,
  });

  /// Who is shown.
  final ParticipantInfo participant;

  /// Smaller avatar and labels (thumbnail rail).
  final bool compact;

  /// Tap handler.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    final theme = scope.theme;
    final accent = theme.accentOf(context);
    final renderer = scope.controller.cameraRendererOf(participant.id);
    final name = _nameOf(participant);
    final micOff = !participant.audioEnabled || participant.audioMuted;
    final hasStream = renderer != null && renderer.srcObject != null;
    final showVideo = participant.videoEnabled && hasStream;

    final tile = Container(
      decoration: BoxDecoration(
        color: theme.tile,
        borderRadius: BorderRadius.circular(theme.radius),
        border: Border.all(
          color: participant.isSelf
              ? accent.withValues(alpha: 0.65)
              : theme.foreground.withValues(alpha: 0.08),
          width: participant.isSelf ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (showVideo)
            RTCVideoView(
              renderer,
              mirror: participant.isSelf,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            )
          else ...[
            // Keeps remote audio playing on platforms that route it through
            // the renderer.
            if (!participant.isSelf && hasStream)
              SizedBox(
                width: 1,
                height: 1,
                child: Opacity(opacity: 0, child: RTCVideoView(renderer)),
              ),
            Center(
              child: CircleAvatar(
                radius: compact ? 20 : 34,
                backgroundColor: accent.withValues(alpha: 0.25),
                child: Text(
                  name.characters.first.toUpperCase(),
                  style: TextStyle(
                    color: theme.foreground,
                    fontSize: compact ? 16 : 26,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
          PositionedDirectional(
            start: compact ? 6 : 10,
            end: compact ? 6 : 10,
            bottom: compact ? 6 : 10,
            child: Row(
              children: [
                Flexible(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (participant.isHost) ...[
                          scope.icon(MeetingIconKind.host,
                              color: Colors.amber.shade300, size: 14),
                          const SizedBox(width: 4),
                        ],
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (participant.isSelf) ...[
                          const SizedBox(width: 4),
                          Text(
                            '(${scope.texts.you})',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: micOff
                        ? theme.danger.withValues(alpha: 0.88)
                        : Colors.black.withValues(alpha: 0.55),
                    shape: BoxShape.circle,
                  ),
                  child: scope.icon(
                    micOff ? MeetingIconKind.micOff : MeetingIconKind.micOn,
                    color: Colors.white,
                    size: 15,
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

/// The default stage: a grid of cameras, any number of screen shares the
/// user can switch between, and a focused view with a thumbnail rail.
class MeetingVideoStage extends StatelessWidget {
  /// Creates the stage.
  const MeetingVideoStage({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    final c = scope.controller;
    final participants = c.participants;
    final canFocus = scope.features.focusOnTap;
    final visibleShares = c.activeShares
        .where((i) => c.screenRendererOf(i.participantId)?.srcObject != null)
        .toList();

    ScreenShareInfo? stageShare;
    ParticipantInfo? stageCamera;
    final focus = c.focus;
    if (focus != null &&
        focus.kind == MeetingFocusKind.share &&
        visibleShares.any((i) => i.participantId == focus.participantId)) {
      stageShare = visibleShares
          .firstWhere((i) => i.participantId == focus.participantId);
    } else if (focus != null &&
        focus.kind == MeetingFocusKind.camera &&
        participants.any((p) => p.id == focus.participantId)) {
      stageCamera = participants.firstWhere((p) => p.id == focus.participantId);
    } else if (visibleShares.isNotEmpty) {
      stageShare = visibleShares.first;
    }

    void Function()? focusOn(String id) =>
        canFocus ? () => c.focusParticipant(id) : null;

    if (stageShare == null && stageCamera == null) {
      return _CameraGrid(participants: participants, onTapOf: focusOn);
    }

    final closeFocus = focus != null ? c.clearFocus : null;
    final accent = scope.theme.accentOf(context);
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (stageShare != null)
                  _ShareStage(
                    key: ValueKey('share-${stageShare.participantId}'),
                    info: stageShare,
                    renderer: c.screenRendererOf(stageShare.participantId)!,
                    sharer: participants
                        .where((p) => p.id == stageShare!.participantId)
                        .firstOrNull,
                  )
                else
                  MeetingParticipantTile(
                    key: ValueKey('camera-${stageCamera!.id}'),
                    participant: stageCamera,
                  ),
                if (closeFocus != null)
                  PositionedDirectional(
                    end: 8,
                    top: 8,
                    child: MeetingIconButton(
                      size: 36,
                      icon: scope.icon(MeetingIconKind.showAll, size: 18),
                      onPressed: closeFocus,
                    ),
                  ),
              ],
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
                final selected = stageShare?.participantId == info.participantId;
                final sharer = participants
                    .where((p) => p.id == info.participantId)
                    .firstOrNull;
                return ChoiceChip(
                  selected: selected,
                  onSelected: (_) => c.focusShare(info.participantId),
                  avatar: scope.icon(
                    info.paused
                        ? MeetingIconKind.sharePaused
                        : MeetingIconKind.screenShare,
                    color: selected ? Colors.white : Colors.greenAccent,
                    size: 16,
                  ),
                  label: Text(sharer == null ? '' : _nameOf(sharer)),
                  selectedColor: accent,
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : Colors.white70,
                    fontSize: 12,
                  ),
                  backgroundColor: scope.theme.button,
                  side: BorderSide.none,
                );
              },
            ),
          ),
        _CameraRail(
          participants:
              participants.where((p) => p.id != stageCamera?.id).toList(),
          onTapOf: focusOn,
        ),
      ],
    );
  }
}

class _CameraGrid extends StatelessWidget {
  const _CameraGrid({required this.participants, required this.onTapOf});

  final List<ParticipantInfo> participants;
  final VoidCallback? Function(String id) onTapOf;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final n = participants.length;
        final columns = width < 600
            ? (n <= 1 ? 1 : 2)
            : width < 1000
                ? (n <= 2 ? 2 : 3)
                : (n <= 2 ? 2 : (n <= 6 ? 3 : 4));
        return GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: width < 600 ? 0.85 : 16 / 10,
          ),
          itemCount: n,
          itemBuilder: (context, index) {
            final p = participants[index];
            return MeetingParticipantTile(
              key: ValueKey(p.id),
              participant: p,
              onTap: onTapOf(p.id),
            );
          },
        );
      },
    );
  }
}

class _CameraRail extends StatelessWidget {
  const _CameraRail({required this.participants, required this.onTapOf});

  final List<ParticipantInfo> participants;
  final VoidCallback? Function(String id) onTapOf;

  @override
  Widget build(BuildContext context) {
    if (participants.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 108,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        itemCount: participants.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final p = participants[index];
          return SizedBox(
            width: 150,
            child: MeetingParticipantTile(
              key: ValueKey(p.id),
              participant: p,
              compact: true,
              onTap: onTapOf(p.id),
            ),
          );
        },
      ),
    );
  }
}

class _ShareStage extends StatelessWidget {
  const _ShareStage({
    super.key,
    required this.info,
    required this.renderer,
    required this.sharer,
  });

  final ScreenShareInfo info;
  final RTCVideoRenderer renderer;
  final ParticipantInfo? sharer;

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    final accent = scope.theme.accentOf(context);
    final sharer = this.sharer;
    return Container(
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(scope.theme.radius),
        border: Border.all(color: accent.withValues(alpha: 0.7), width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RTCVideoView(
            renderer,
            objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
          ),
          if (info.paused)
            ColoredBox(
              color: Colors.black.withValues(alpha: 0.55),
              child: Center(
                child: scope.icon(MeetingIconKind.sharePaused,
                    color: Colors.white70, size: 48),
              ),
            ),
          if (sharer != null)
            PositionedDirectional(
              start: 12,
              top: 12,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    scope.icon(MeetingIconKind.screenShare,
                        color: Colors.greenAccent, size: 15),
                    const SizedBox(width: 6),
                    Text(
                      _nameOf(sharer),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (sharer.isSelf) ...[
                      const SizedBox(width: 4),
                      Text(
                        '(${scope.texts.you})',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
