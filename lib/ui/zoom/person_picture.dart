import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import 'zoom_palette.dart';

/// Draws the camera or the screen of [person], and tells the meeting how large.
/// The others then send no more than that, and nothing while it is covered.
class PersonPicture extends StatefulWidget {
  final MaglisParticipant person;
  final MaglisPicture kind;

  const PersonPicture(
    this.person, {
    super.key,
    this.kind = MaglisPicture.camera,
  });

  /// A small window stays small on a sharp screen: at arm's length nobody sees
  /// the difference, and it costs three times as much.
  static MaglisPictureSize sizeOf(Size box, double pixelRatio) =>
      box.longestSide * min(pixelRatio, 1.8) > 360
      ? MaglisPictureSize.full
      : MaglisPictureSize.small;

  @override
  State<PersonPicture> createState() => _PersonPictureState();
}

class _PersonPictureState extends State<PersonPicture> {
  final MaglisController _maglis = MaglisController.instance;

  @override
  void dispose() {
    _maglis.hidePicture(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final person = widget.person;
    final isCamera = widget.kind == MaglisPicture.camera;
    final renderer = isCamera ? person.renderer : person.screenRenderer;
    if (renderer == null) {
      _maglis.hidePicture(this);
      return const SizedBox.shrink();
    }
    // The Mushaf stays built while the meeting is in front of it, and the
    // meeting while another page is. Both turn their tickers off then.
    final isVisible = TickerMode.valuesOf(context).enabled;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        if (person.isLocal || !isVisible) {
          _maglis.hidePicture(this);
        } else {
          _maglis.showPicture(
            this,
            person.id,
            widget.kind,
            PersonPicture.sizeOf(box.biggest, pixelRatio),
          );
        }
        return RTCVideoView(
          renderer,
          mirror: isCamera && person.isLocal && _maglis.isFrontCamera,
          objectFit: isCamera
              ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover
              : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
        );
      },
    );
  }
}

/// In place of a picture that would have taken the voice with it.
class WeakConnectionBadge extends StatelessWidget {
  const WeakConnectionBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 24,
    height: 24,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.62),
      shape: BoxShape.circle,
    ),
    child: Icon(
      Icons.signal_cellular_connected_no_internet_0_bar_rounded,
      size: 14,
      color: ZoomPalette.handAmber,
      semanticLabel: context.l10n.meetingWeakConnection,
    ),
  );
}
