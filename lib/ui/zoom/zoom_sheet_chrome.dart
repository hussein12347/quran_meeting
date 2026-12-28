import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../design/ui_style.dart';
import '../widgets/app_banner.dart';
import 'zoom_palette.dart';

/// The rounded box of every meeting sheet, before and during a meeting.
class ZoomSheetFrame extends StatelessWidget {
  final Color backgroundColor;
  final Widget child;
  final double? height;
  final BoxConstraints? constraints;
  final EdgeInsetsGeometry padding;
  final bool handleKeyboardInsets;

  const ZoomSheetFrame({
    super.key,
    required this.backgroundColor,
    required this.child,
    this.height,
    this.constraints,
    this.padding = const EdgeInsets.fromLTRB(20, 12, 20, 24),
    this.handleKeyboardInsets = true,
  });

  @override
  Widget build(BuildContext context) {
    final sheet = Container(
      height: height,
      constraints: constraints,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      padding: padding,
      child: SafeArea(
        top: false,
        child: child,
      ),
    );
    // The page behind it shows the banner where this sheet covers it.
    final body = BannerAboveSheet(sheet: sheet);
    if (!handleKeyboardInsets) return body;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: body,
    );
  }
}

class ZoomSheetHandle extends StatelessWidget {
  final Color color;

  const ZoomSheetHandle({super.key, this.color = Colors.white24});

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 36,
          height: 4,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      );
}

/// The name of a dark sheet with a leading X close button, centered title, and
/// optional trailing action — matching Zoom Workplace mobile sheets.
class MeetingSheetHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const MeetingSheetHeader(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 4, 4),
    child: Row(
      children: [
        IconButton(
          tooltip: context.l10n.close,
          onPressed: () => Navigator.pop(context),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          padding: EdgeInsets.zero,
          icon: const Icon(
            Icons.close_rounded,
            color: ZoomPalette.textPrimary,
            size: 22,
          ),
        ),
        Expanded(
          child: Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiType.title(ZoomPalette.textPrimary, size: 17),
          ),
        ),
        if (trailing != null)
          trailing!
        else
          const SizedBox(width: 48, height: 48),
      ],
    ),
  );
}

extension MeetingName on MaglisParticipant {
  /// The name to show, also for someone who has not given one.
  String nameIn(AppLocalizations l10n) => displayName.isNotEmpty
      ? displayName
      : isLocal
      ? l10n.roomYou
      : l10n.roomGuest;
}

/// A person without a picture: rounded-square Zoom initial avatar matching
/// Zoom Workplace (`D`), or a figure when there is no name.
class MeetingAvatar extends StatelessWidget {
  final String id;
  final String name;
  final double radius;

  const MeetingAvatar({
    super.key,
    required this.id,
    required this.name,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final double size = radius * 2;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: ZoomPalette.avatarColorFor(id),
        borderRadius: BorderRadius.circular((size * 0.22).clamp(6, 20)),
      ),
      child: name.trim().isEmpty
          ? Icon(Icons.person_rounded, size: radius * 1.1, color: Colors.white)
          : Text(
              ZoomPalette.initialsOf(name),
              textScaler: TextScaler.noScaling,
              style: UiType.display(
                Colors.white,
                size: radius * 0.72,
                weight: FontWeight.w500,
              ),
            ),
    );
  }
}

/// A round switch for the microphone or the camera. Dark Zoom style: crisp red
/// icon on a soft red-tinted control when off, white icon on neutral fill when
/// on.
class MeetingRoundButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isOff;
  final VoidCallback? onTap;

  const MeetingRoundButton({
    super.key,
    required this.icon,
    required this.label,
    this.isOff = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onTap,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    style: IconButton.styleFrom(
      backgroundColor: isOff
          ? ZoomPalette.controlMutedFill
          : ZoomPalette.controlFill,
      foregroundColor: isOff ? ZoomPalette.mutedRed : Colors.white,
      side: BorderSide(
        color: isOff
            ? ZoomPalette.mutedRed.withValues(alpha: 0.35)
            : Colors.white.withValues(alpha: 0.10),
      ),
      fixedSize: const Size.square(50),
    ),
    icon: Icon(icon, size: 24),
  );
}
