import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../design/system_bars.dart';
import '../design/ui_style.dart';
import 'person_picture.dart';
import 'video_toggle.dart';
import 'zoom_palette.dart';
import 'zoom_pip_overlay.dart';
import 'zoom_sheet_chrome.dart';

/// The Mushaf, and during a meeting the people in it: in a strip above the page
/// where the screen is tall enough, else in a small window that floats over it.
class MeetingOverMushaf extends StatelessWidget {
  final Widget mushaf;

  /// Back to the meeting.
  final VoidCallback onReturn;
  final VoidCallback onBringEveryone;

  const MeetingOverMushaf({
    super.key,
    required this.mushaf,
    required this.onReturn,
    required this.onBringEveryone,
  });

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    final media = MediaQuery.of(context);
    return ListenableBuilder(
      listenable: maglis.sessionListenable,
      child: mushaf,
      builder: (context, mushaf) {
        final bool hasStrip = maglis.inSession && MeetingStrip.fits(media);
        return Stack(
          fit: StackFit.expand,
          children: [
            // Around the Mushaf at all times: added only for a meeting, it
            // would make the Mushaf start anew.
            MediaQuery(
              data: hasStrip ? MeetingStrip.below(media) : media,
              child: mushaf!,
            ),
            if (hasStrip)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: MeetingStrip(
                  onReturn: onReturn,
                  onBringEveryone: onBringEveryone,
                ),
              )
            else
              ZoomPipOverlay(
                onExpand: onReturn,
                onBringEveryone: onBringEveryone,
              ),
          ],
        );
      },
    );
  }
}

/// Everyone in the meeting above the open Mushaf, with the way back to them and
/// the microphone and the camera in reach.
class MeetingStrip extends StatelessWidget {
  static const double height = 64;

  /// Wider than this, [MushafView] shows a page and not the whole screen.
  static const double _widest = 650;

  /// What [MushafView] keeps free above the page and below it.
  static const double _pageTop = 4, _pageBottom = 74;

  /// The lines of a page begin to touch when it is less high than this, for
  /// its width.
  static const double _pageRatio = 1.57;

  final VoidCallback onReturn;
  final VoidCallback onBringEveryone;

  const MeetingStrip({
    super.key,
    required this.onReturn,
    required this.onBringEveryone,
  });

  static EdgeInsets _safe(MediaQueryData media) => EdgeInsets.fromLTRB(
    math.max(media.padding.left, media.viewPadding.left),
    math.max(media.padding.top, media.viewPadding.top),
    math.max(media.padding.right, media.viewPadding.right),
    math.max(media.padding.bottom, media.viewPadding.bottom),
  );

  /// Whether the page keeps room for its 15 lines below the strip.
  static bool fits(MediaQueryData media) {
    final Size size = media.size;
    if (size.width > _widest || size.width >= size.height) return false;
    final safe = _safe(media);
    final double page =
        size.height - safe.vertical - height - _pageTop - _pageBottom;
    return page >= (size.width - safe.horizontal) * _pageRatio;
  }

  /// What is left of the screen below the strip.
  static MediaQueryData below(MediaQueryData media) {
    final double top = _safe(media).top + height;
    return media.copyWith(
      padding: media.padding.copyWith(top: top),
      viewPadding: media.viewPadding.copyWith(top: top),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    final l10n = context.l10n;
    final c = context.colors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final safe = _safe(MediaQuery.of(context));
    final bool isMuted = maglis.isMicMuted;
    final bool hasVideo = maglis.isVideoOn;
    return Material(
      color: isDark ? c.surfaceHigh : c.surface,
      shape: Border(bottom: BorderSide(color: UiFill.line(c, isDark))),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          safe.left + 4,
          safe.top,
          safe.right + 4,
          0,
        ),
        child: SizedBox(
          height: height,
          child: Row(
            children: [
              IconButton(
                tooltip: l10n.dockBackToMeeting,
                onPressed: onReturn,
                visualDensity: VisualDensity.standard,
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                icon: Icon(Icons.arrow_back_rounded, color: c.text, size: 24),
              ),
              Expanded(
                // The button beside it says the same to a screen reader.
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: onReturn,
                  child: _Faces([
                    ...maglis.participants.where((p) => !p.isLocal),
                    ...maglis.participants.where((p) => p.isLocal),
                  ]),
                ),
              ),
              _StripButton(
                icon: isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                label: isMuted ? l10n.meetingUnmute : l10n.meetingMute,
                isOff: isMuted,
                onTap: () {
                  UiTouch.tick();
                  unawaited(maglis.toggleMic());
                },
              ),
              _StripButton(
                icon: hasVideo
                    ? Icons.videocam_rounded
                    : Icons.videocam_off_rounded,
                label: hasVideo ? l10n.roomStopVideo : l10n.roomStartVideo,
                isOff: !hasVideo,
                onTap: () => unawaited(toggleVideoOrTell(context)),
              ),
              MeetingMushafMenu(onBringEveryone: onBringEveryone),
            ],
          ),
        ),
      ),
    );
  }
}

class _StripButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isOff;
  final VoidCallback onTap;

  const _StripButton({
    required this.icon,
    required this.label,
    required this.isOff,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return IconButton(
      tooltip: label,
      onPressed: onTap,
      // Drawn as 42, and 48 to the finger.
      visualDensity: VisualDensity.standard,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(42),
        minimumSize: const Size.square(42),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.padded,
        backgroundColor: (isOff ? c.red : c.text).withValues(alpha: 0.10),
        foregroundColor: isOff ? c.red : c.text,
      ),
      icon: Icon(icon, size: 22),
    );
  }
}

class _Faces extends StatelessWidget {
  static const double _gap = 6;

  final List<MaglisParticipant> people;

  const _Faces(this.people);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final double size =
          ((box.maxWidth + _gap) / math.max(1, people.length) - _gap).clamp(
            32.0,
            46.0,
          );
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Row(
            children: [
              for (final (i, person) in people.indexed)
                Padding(
                  key: ValueKey(person.id),
                  padding: EdgeInsetsDirectional.only(start: i == 0 ? 0 : _gap),
                  child: _Face(person, size: size),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _Face extends StatelessWidget {
  /// Between the picture and the ring around it.
  static const double _ring = 3.5;

  final MaglisParticipant person;
  final double size;

  const _Face(this.person, {required this.size});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final c = context.colors;
    final (IconData, Color, String)? mark = person.isReciting
        ? (
            Icons.menu_book_rounded,
            ZoomPalette.deepGreen,
            l10n.roomReciting,
          )
        : person.handRaised
        ? (Icons.back_hand_rounded, ZoomPalette.deepAmber, l10n.roomRaiseHand)
        : person.micMuted
        ? (Icons.mic_off_rounded, ZoomPalette.endRed, l10n.meetingAudioMuted)
        : null;
    return Semantics(
      label: [person.nameIn(l10n), ?mark?.$3].join(', '),
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.all(_ring),
                  child: person.hasVideoFrame
                      ? ClipOval(child: PersonPicture(person))
                      : MeetingAvatar(
                          id: person.id,
                          name: person.displayName,
                          radius: size / 2 - _ring,
                        ),
                ),
              ),
              Positioned.fill(
                child: SpeakingRing(
                  person,
                  color: c.green,
                  radius: BorderRadius.circular(size),
                ),
              ),
              if (mark case (final icon, final color, _))
                PositionedDirectional(
                  end: 0,
                  bottom: 0,
                  child: Container(
                    width: 17,
                    height: 17,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(color: c.surface, width: 1.5),
                    ),
                    child: Icon(icon, size: 10, color: Colors.white),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
