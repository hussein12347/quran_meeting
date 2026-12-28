import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../design/system_bars.dart';
import '../design/ui_style.dart';
import 'person_picture.dart';
import 'video_toggle.dart';
import 'zoom_palette.dart';
import 'zoom_sheet_chrome.dart';

/// The floating window over the open Mushaf during a meeting. Shows the active speaker/reciter with quick Mute, Video, Collapse,
/// and Return (Hide Mushaf) controls, and snaps neatly to screen edges on drag.
class ZoomPipOverlay extends StatefulWidget {
  final VoidCallback onExpand;
  final VoidCallback onBringEveryone;

  const ZoomPipOverlay({
    super.key,
    required this.onExpand,
    required this.onBringEveryone,
  });

  @override
  State<ZoomPipOverlay> createState() => _ZoomPipOverlayState();
}

class _ZoomPipOverlayState extends State<ZoomPipOverlay> {
  final ValueNotifier<Offset?> _pos = ValueNotifier<Offset?>(null);
  bool _collapsed = false;
  double _dragDistance = 0;

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  MaglisParticipant _pickFeatured(List<MaglisParticipant> participants) {
    for (final p in participants) {
      if (p.isReciting && !p.isLocal) return p;
    }
    final speaker = MaglisController.instance.mainSpeakerId.value;
    for (final p in participants) {
      if (p.id == speaker && !p.isLocal) return p;
    }
    for (final p in participants) {
      if (!p.isLocal && p.hasVideoFrame) return p;
    }
    for (final p in participants) {
      if (!p.isLocal) return p;
    }
    return participants.first;
  }

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        maglis.sessionListenable,
        maglis.mainSpeakerId,
      ]),
      builder: (context, _) {
        if (!maglis.inSession) return const SizedBox.shrink();
        final participants = maglis.participants;
        if (participants.isEmpty) return const SizedBox.shrink();

        final featured = _pickFeatured(participants);
        final isWide = MediaQuery.sizeOf(context).width >= 760;
        final safe = MediaQuery.paddingOf(context);
        final cardW = isWide ? 182.0 : 138.0;
        final cardH = isWide ? 120.0 : 96.0;

        final content = _collapsed
            ? _CollapsedPill(
                count: participants.length,
                micMuted: maglis.isMicMuted,
                isReciting: maglis.isLocalReciting || maglis.isRemoteReciting,
                onTapExpand: widget.onExpand,
                onTapUncollapse: () => setState(() => _collapsed = false),
              )
            : _ExpandedPipCard(
                participant: featured,
                count: participants.length,
                localMicMuted: maglis.isMicMuted,
                localVideoOn: maglis.isVideoOn,
                width: cardW,
                height: cardH,
                onExpand: widget.onExpand,
                onCollapse: () => setState(() => _collapsed = true),
                onToggleMic: () {
                  UiTouch.tick();
                  unawaited(maglis.toggleMic());
                },
                onToggleVideo: () => unawaited(toggleVideoOrTell(context)),
                onBringEveryone: widget.onBringEveryone,
              );

        return Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final estW = _collapsed ? 128.0 : cardW;
              final estH = _collapsed ? 42.0 : cardH + 46.0;
              final minX = safe.left + 10.0;
              final maxX = (constraints.maxWidth - estW - safe.right - 10.0)
                  .clamp(minX, constraints.maxWidth);
              final minY = safe.top + 12.0;
              final maxY = (constraints.maxHeight - estH - safe.bottom - 92.0)
                  .clamp(minY, constraints.maxHeight);

              final isRtl = Directionality.of(context) == TextDirection.rtl;
              final defaultPos = Offset(isRtl ? minX : maxX, minY + 4);

              return ValueListenableBuilder<Offset?>(
                valueListenable: _pos,
                builder: (context, rawPos, child) {
                  final pos = Offset(
                    (rawPos?.dx ?? defaultPos.dx).clamp(minX, maxX),
                    (rawPos?.dy ?? defaultPos.dy).clamp(minY, maxY),
                  );
                  return Stack(
                    children: [
                      AnimatedPositioned(
                        duration: _dragDistance > 0
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        left: pos.dx,
                        top: pos.dy,
                        child: GestureDetector(
                          onPanStart: (_) => _dragDistance = 0,
                          onPanUpdate: (d) {
                            _dragDistance += d.delta.distance;
                            final cur = _pos.value ?? defaultPos;
                            _pos.value = Offset(
                              (cur.dx + d.delta.dx).clamp(minX, maxX),
                              (cur.dy + d.delta.dy).clamp(minY, maxY),
                            );
                          },
                          onPanEnd: (_) {
                            // Snap neatly to closest horizontal edge like Zoom PiP
                            final cur = _pos.value ?? defaultPos;
                            final midX = (minX + maxX) / 2;
                            final snappedX = cur.dx < midX ? minX : maxX;
                            _dragDistance = 0;
                            _pos.value = Offset(snappedX, cur.dy);
                          },
                          onTap: () {
                            if (_dragDistance < 8) widget.onExpand();
                          },
                          child: child,
                        ),
                      ),
                    ],
                  );
                },
                child: content,
              );
            },
          ),
        );
      },
    );
  }
}

class _CollapsedPill extends StatelessWidget {
  final int count;
  final bool micMuted;
  final bool isReciting;
  final VoidCallback onTapExpand;
  final VoidCallback onTapUncollapse;

  const _CollapsedPill({
    required this.count,
    required this.micMuted,
    required this.isReciting,
    required this.onTapExpand,
    required this.onTapUncollapse,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: ZoomPalette.barGlass,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: isReciting
                ? ZoomPalette.speakingGreen
                : ZoomPalette.tileBorder,
            width: isReciting ? 1.8 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.42),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: ZoomPalette.speakingGreen,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              micMuted ? Icons.mic_off_rounded : Icons.videocam_rounded,
              size: 15,
              color: micMuted ? ZoomPalette.mutedRed : ZoomPalette.textPrimary,
            ),
            const SizedBox(width: 4),
            Text(
              '$count',
              style: const TextStyle(
                color: ZoomPalette.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              onTap: onTapExpand,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Icon(
                  Icons.open_in_full_rounded,
                  size: 15,
                  color: ZoomPalette.accent,
                  semanticLabel: context.l10n.dockBackToMeeting,
                ),
              ),
            ),
            const SizedBox(width: 2),
            InkWell(
              onTap: onTapUncollapse,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Icon(
                  Icons.visibility_outlined,
                  size: 15,
                  color: ZoomPalette.textPrimary,
                  semanticLabel: context.l10n.dockShow,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpandedPipCard extends StatelessWidget {
  final MaglisParticipant participant;
  final int count;
  final bool localMicMuted;
  final bool localVideoOn;
  final double width;
  final double height;
  final VoidCallback onExpand;
  final VoidCallback onCollapse;
  final VoidCallback onToggleMic;
  final VoidCallback onToggleVideo;
  final VoidCallback onBringEveryone;

  const _ExpandedPipCard({
    required this.participant,
    required this.count,
    required this.localMicMuted,
    required this.localVideoOn,
    required this.width,
    required this.height,
    required this.onExpand,
    required this.onCollapse,
    required this.onToggleMic,
    required this.onToggleVideo,
    required this.onBringEveryone,
  });

  @override
  Widget build(BuildContext context) {
    final p = participant;
    final hasVideo = p.hasVideoFrame;
    return Material(
      color: Colors.transparent,
      child: Container(
        width: width,
        decoration: BoxDecoration(
          color: ZoomPalette.tileBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: ZoomPalette.tileBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: width,
              height: height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasVideo)
                    PersonPicture(p)
                  else
                    Container(
                      color: ZoomPalette.tileBg,
                      alignment: Alignment.center,
                      child: MeetingAvatar(
                        id: p.id,
                        name: p.displayName,
                        radius: 22,
                      ),
                    ),
                  // Top row: Live badge + More + Collapse
                  Positioned(
                    top: 0,
                    left: 5,
                    right: 0,
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: ZoomPalette.scrim,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: const BoxDecoration(
                                  color: ZoomPalette.speakingGreen,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '$count',
                                style: const TextStyle(
                                  color: ZoomPalette.textPrimary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        if (p.isPictureHeldBack) const WeakConnectionBadge(),
                        MeetingMushafMenu(
                          onBringEveryone: onBringEveryone,
                          child: const _CardButton(Icons.more_horiz_rounded),
                        ),
                        InkWell(
                          onTap: onCollapse,
                          borderRadius: BorderRadius.circular(999),
                          child: _CardButton(
                            Icons.close_fullscreen_rounded,
                            label: context.l10n.hide,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Bottom name tag
                  Positioned(
                    left: 5,
                    right: 5,
                    bottom: 5,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: ZoomPalette.scrim,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          p.nameIn(context.l10n),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: ZoomPalette.textPrimary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: SpeakingRing(
                      p,
                      color: ZoomPalette.speakingGreen,
                      radius: const BorderRadius.vertical(
                        top: Radius.circular(13),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Zoom PiP quick controls: Hide Mushaf / Return + Mute + Video
            Container(
              height: 44,
              color: ZoomPalette.barBg,
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: onExpand,
                      borderRadius: BorderRadius.circular(6),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.open_in_full_rounded,
                                color: ZoomPalette.accent,
                                size: 13,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                context.l10n.roomReturn,
                                textScaler: TextScaler.noScaling,
                                style: UiType.display(
                                  ZoomPalette.accent,
                                  size: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 16,
                    color: ZoomPalette.tileBorder,
                  ),
                  InkWell(
                    onTap: onToggleMic,
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9.5,
                        vertical: 13,
                      ),
                      child: Icon(
                        localMicMuted
                            ? Icons.mic_off_rounded
                            : Icons.mic_rounded,
                        size: 17,
                        semanticLabel: localMicMuted
                            ? context.l10n.meetingUnmute
                            : context.l10n.meetingMute,
                        color: localMicMuted
                            ? ZoomPalette.mutedRed
                            : ZoomPalette.textPrimary,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: onToggleVideo,
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9.5,
                        vertical: 13,
                      ),
                      child: Icon(
                        localVideoOn
                            ? Icons.videocam_rounded
                            : Icons.videocam_off_rounded,
                        size: 17,
                        semanticLabel: localVideoOn
                            ? context.l10n.roomStopVideo
                            : context.l10n.roomStartVideo,
                        color: localVideoOn
                            ? ZoomPalette.textPrimary
                            : ZoomPalette.mutedRed,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small round button on a picture, larger to the finger than it looks.
class _CardButton extends StatelessWidget {
  final IconData icon;
  final String? label;

  const _CardButton(this.icon, {this.label});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 6, 6, 18),
    child: Container(
      padding: const EdgeInsets.all(5),
      decoration: const BoxDecoration(
        color: ZoomPalette.scrim,
        shape: BoxShape.circle,
      ),
      child: Icon(
        icon,
        color: ZoomPalette.textPrimary,
        size: 14,
        semanticLabel: label,
      ),
    ),
  );
}

/// What else somebody does in a meeting with the Mushaf open.
class MeetingMushafMenu extends StatelessWidget {
  final VoidCallback onBringEveryone;

  /// In place of the usual three dots.
  final Widget? child;

  const MeetingMushafMenu({
    super.key,
    required this.onBringEveryone,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    final l10n = context.l10n;
    final c = context.colors;
    PopupMenuItem<VoidCallback> item(
      IconData icon,
      String label,
      VoidCallback action,
    ) => PopupMenuItem(
      value: action,
      child: Row(
        children: [
          Icon(icon, size: 22, color: c.primary),
          const SizedBox(width: 14),
          Flexible(child: Text(label, style: UiType.rowTitle(c.text))),
        ],
      ),
    );
    return PopupMenuButton<VoidCallback>(
      tooltip: l10n.homeMore,
      style: const ButtonStyle(
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
      ),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        item(Icons.auto_stories_rounded, l10n.roomSyncPage, onBringEveryone),
        item(
          Icons.back_hand_rounded,
          maglis.handRaised ? l10n.roomLowerHand : l10n.roomRaiseHand,
          maglis.toggleHandRaise,
        ),
      ],
      icon: child == null
          ? Icon(Icons.more_vert_rounded, color: c.text, size: 24)
          : null,
      child: child,
    );
  }
}

/// The ring around somebody whose voice can be heard. It listens by itself, so
/// that their picture is not built again with every word.
class SpeakingRing extends StatelessWidget {
  final MaglisParticipant person;
  final Color color;
  final BorderRadius radius;

  const SpeakingRing(
    this.person, {
    super.key,
    required this.color,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ValueListenableBuilder<Set<String>>(
      valueListenable: MaglisController.instance.speakers,
      builder: (context, speakers, _) => AnimatedOpacity(
        duration: UiMotion.instant,
        opacity: person.isReciting || speakers.contains(person.id) ? 1 : 0,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: color, width: 2.4),
          ),
        ),
      ),
    ),
  );
}
