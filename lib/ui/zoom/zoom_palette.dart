import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../meeting/meeting_store.dart';
import '../design/ui_style.dart';

/// Authentic Zoom Workplace palette tokens.
///
/// The active meeting window stays dark in every app theme so video feeds and
/// the green active-speaker outline stay crisp and unmistakable, matching the
/// clean charcoal/black canvas of Zoom Meeting.
abstract final class ZoomPalette {
  // Brand & quick-action colors (authentic Zoom Workplace from video frames)
  static const Color blue = Color(0xFF0B5CFF);

  /// Links and subtle controls on dark meeting surfaces.
  static const Color blueBright = Color(0xFF4A8FFF);
  static const Color orange = Color(0xFFFF742E);
  static const Color orangeDeep = Color(0xFFE05C1B);

  /// Zoom's iconic bright green Share slot — repurposed for the Mushaf button.
  static const Color mushafTeal = Color(0xFF23D959);
  static const Color mushafTealDeep = Color(0xFF15A847);

  static const Color endRed = Color(0xFFE02828);
  static const Color mutedRed = Color(0xFFFF453A);
  static const Color speakingGreen = Color(0xFF30D158);
  static const Color shieldGreen = Color(0xFF30D158);
  static const Color handAmber = Color(0xFFFFCC00);

  // Crisp authentic Zoom Workplace pure-black surfaces.
  static const Color stageBg = Color(0xFF000000);
  static const Color stageElevated = Color(0xFF111113);
  static const Color barBg = Color(0xFF000000);
  static const Color barGlass = Color(0xF00E0E10);
  static const Color controlFill = Color(0xFF1C1C1F);
  static const Color controlMutedFill = Color(0x33FF453A);

  // Legacy aliases kept for locked widgets/tests outside the editable set.
  static const Color chromeBar = barBg;
  static const Color tileBg = stageElevated;
  static const Color tileBorder = Color(0xFF2C2C2E);
  static const Color pillBg = controlFill;

  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFAEAEB2);

  // Each participant keeps a deterministic avatar color.
  static const List<Color> _avatarColors = [
    Color(0xFF2B7CE9),
    Color(0xFF16A36D),
    Color(0xFF8B5CF6),
    Color(0xFFEC4899),
    Color(0xFFF59E0B),
    Color(0xFF0D9488),
    Color(0xFF6366F1),
    Color(0xFFEF4444),
  ];

  static Color avatarColorFor(String id) {
    var hash = 0;
    for (final unit in id.codeUnits) {
      hash = (hash * 31 + unit) & 0x7FFFFFFF;
    }
    return _avatarColors[hash % _avatarColors.length];
  }

  static String initialsOf(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'Q';
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length == 1) {
      final runes = parts.first.runes.take(2).toList();
      return String.fromCharCodes(runes).toUpperCase();
    }
    return (String.fromCharCode(parts.first.runes.first) +
            String.fromCharCode(parts.last.runes.first))
        .toUpperCase();
  }
}

/// Solid flat button unaffected by `AppThemeBuilder.filledButtonTheme`'s
/// gradient `backgroundBuilder`, so Zoom Red / Blue / Dark buttons always show
/// their true solid color.
class ZoomSolidButton extends StatelessWidget {
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? disabledBackgroundColor;
  final Color? disabledForegroundColor;
  final BorderRadiusGeometry borderRadius;
  final EdgeInsetsGeometry padding;
  final double minHeight;
  final VoidCallback? onPressed;
  final Widget child;

  const ZoomSolidButton({
    super.key,
    required this.backgroundColor,
    this.foregroundColor = Colors.white,
    this.disabledBackgroundColor,
    this.disabledForegroundColor,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.minHeight = 40,
    required this.onPressed,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null;
    final Color bg = enabled
        ? backgroundColor
        : (disabledBackgroundColor ?? backgroundColor.withValues(alpha: 0.4));
    final Color fg = enabled
        ? foregroundColor
        : (disabledForegroundColor ?? foregroundColor.withValues(alpha: 0.6));
    return Material(
      color: bg,
      borderRadius: borderRadius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight, minWidth: 48),
          child: Padding(
            padding: padding,
            child: IconTheme.merge(
              data: IconThemeData(color: fg),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: fg),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Light/Sepia/Dark surface colors used on the Zoom Home & Pre-join sheets.
class ZoomSurfaceColors {
  final Color bg;
  final Color surface;
  final Color card;
  final Color text;
  final Color sub;
  final Color accent;
  final Color hairline;
  final bool isDark;

  const ZoomSurfaceColors({
    required this.bg,
    required this.surface,
    required this.card,
    required this.text,
    required this.sub,
    required this.accent,
    required this.hairline,
    required this.isDark,
  });

  static ZoomSurfaceColors of(BuildContext context) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Warm eye-comfort neutral canvases for light mode, while harmoniously
    // honoring Sepia & Dark app themes.
    final isSepia = !isDark && c.bg.r > 0.9 && c.bg.b < 0.9;
    if (isSepia) {
      return ZoomSurfaceColors(
        bg: c.bg,
        surface: c.surface,
        card: c.surfaceHigh,
        text: c.text,
        sub: c.muted,
        accent: ZoomPalette.blue,
        hairline: c.border,
        isDark: false,
      );
    }
    if (isDark) {
      return const ZoomSurfaceColors(
        bg: Color(0xFF000000),
        surface: Color(0xFF000000),
        card: Color(0xFF161618),
        text: Color(0xFFFFFFFF),
        sub: Color(0xFF8E8E93),
        accent: ZoomPalette.blueBright,
        hairline: Color(0xFF1F1F22),
        isDark: true,
      );
    }
    return const ZoomSurfaceColors(
      bg: Color(0xFFFFFFFF),
      surface: Color(0xFFFFFFFF),
      card: Color(0xFFF5F5F7),
      text: Color(0xFF111111),
      sub: Color(0xFF6E6E73),
      accent: ZoomPalette.blue,
      hairline: Color(0xFFE5E5EA),
      isDark: false,
    );
  }
}

/// Sends the invitation with the share sheet of the device.
void shareZoomInvite({
  required String code,
  required String title,
  String? timeLabel,
}) {
  final text = MeetingStore.buildInviteText(
    code: code,
    title: title,
    timeLabel: timeLabel,
  );
  unawaited(SharePlus.instance.share(ShareParams(text: text)));
}
