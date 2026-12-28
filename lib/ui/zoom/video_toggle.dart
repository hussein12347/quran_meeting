import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../maglis/maglis_controller.dart';
import '../design/system_bars.dart';
import '../design/ui_style.dart';
import 'zoom_palette.dart';

/// Switches the camera on or off, and says so when none opens: a phone asks
/// for permission only once, so the button would seem to do nothing.
Future<void> toggleVideoOrTell(BuildContext context) async {
  UiTouch.tick();
  final maglis = MaglisController.instance;
  // An overlay, as a room has no Scaffold that could show a SnackBar.
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  final String text = context.l10n.prejoinCameraBlocked;
  final bool wasOn = maglis.isVideoOn;
  final bool isOn = await maglis.toggleVideo();
  // Switched off again, or left, while it was opening is no failure.
  if (wasOn || isOn || maglis.isVideoWanted || !maglis.inSession) return;
  if (overlay == null || !overlay.mounted) return;
  _notice?.remove();
  final notice = _notice = OverlayEntry(builder: (_) => _Notice(text));
  overlay.insert(notice);
  Timer(const Duration(seconds: 3), () {
    if (_notice != notice) return;
    _notice = null;
    notice.remove();
  });
}

OverlayEntry? _notice;

class _Notice extends StatelessWidget {
  final String text;

  const _Notice(this.text);

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Align(
      alignment: const Alignment(0, 0.7),
      child: IgnorePointer(
        child: Semantics(
          liveRegion: true,
          child: Material(
            color: ZoomPalette.controlFill,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.videocam_off_rounded,
                    color: ZoomPalette.mutedRed,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      text,
                      style: UiType.body(
                        ZoomPalette.textPrimary,
                        size: 14,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
