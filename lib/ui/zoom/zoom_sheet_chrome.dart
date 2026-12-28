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

  const ZoomSheetHandle({super.key, this.color = ZoomPalette.tileBorder});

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

/// A person without a picture: their initials on a rounded square, like Zoom, or
/// a figure when there is no name.
class MeetingAvatar extends StatelessWidget {
  final String id;
  final String name;
  final double radius;

  /// What they call themselves, where [name] is only our name for them.
  final String? colorName;

  const MeetingAvatar({
    super.key,
    required this.id,
    required this.name,
    required this.radius,
    this.colorName,
  });

  @override
  Widget build(BuildContext context) {
    final double size = radius * 2;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: ZoomPalette.avatarColorFor(id: id, name: colorName ?? name),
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

/// Somebody is waiting for something in here.
class AlertDot extends StatelessWidget {
  const AlertDot({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 11,
    height: 11,
    decoration: BoxDecoration(
      color: ZoomPalette.handAmber,
      shape: BoxShape.circle,
      border: Border.all(color: ZoomPalette.barBg, width: 2),
    ),
  );
}
