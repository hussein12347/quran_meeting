import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../meeting/meeting_store.dart';
import '../design/ui_style.dart';

/// Authentic Zoom Meeting / Zoom Workplace palette tokens.
///
/// The active meeting window stays dark in every app theme so video feeds and
/// the green active-speaker outline stay crisp and unmistakable.
abstract final class ZoomPalette {
  // Brand & quick-action colors (Zoom Workplace)
  static const Color blue = Color(0xFF0E71EB);
  static const Color blueDeep = Color(0xFF0B5CFF);

  /// Links and subtle controls on dark meeting surfaces.
  static const Color blueBright = Color(0xFF5CA4FF);
  static const Color orange = Color(0xFFFF742E);
  static const Color orangeDeep = Color(0xFFE85D1A);

  /// Zoom's iconic bright emerald Share slot — repurposed for the Mushaf button.
  static const Color mushafTeal = Color(0xFF0EB56D);
  static const Color mushafTealDeep = Color(0xFF09985A);

  static const Color endRed = Color(0xFFE02828);
  static const Color endRedPressed = Color(0xFFC21E1E);
  static const Color mutedRed = Color(0xFFFF4D4F);
  static const Color speakingGreen = Color(0xFF27D865);
  static const Color shieldGreen = Color(0xFF27D865);
  static const Color handAmber = Color(0xFFFBBF24);

  // Dark meeting window chrome (pure Zoom look)
  static const Color stageBg = Color(0xFF000000);
  static const Color chromeBar = Color(0xFF17171A);
  static const Color chromeBorder = Color(0xFF2A2A2F);
  static const Color tileBg = Color(0xFF1E1F24);
  static const Color tileBorder = Color(0xFF2E3037);
  static const Color sheetBg = Color(0xFF1B1C20);
  static const Color pillBg = Color(0xFF2D2F36);

  /// Muted mic / video-off control fill and icon color (Zoom dark style).
  static const Color offFill = Color(0xFF2D2F36);
  static const Color offInk = Color(0xFFFF4D4F);

  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textMuted = Color(0xFFA0A4AD);

  // Each participant keeps a deterministic avatar color.
  static const List<Color> _avatarColors = [
    Color(0xFF0E71EB),
    Color(0xFF0EB56D),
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
          constraints: BoxConstraints(minHeight: minHeight),
          child: Padding(
            padding: padding,
            child: IconTheme.merge(
              data: IconThemeData(color: fg),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: fg),
                child: Center(widthFactor: 1, child: child),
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
  final Color divider;
  final Color accent;
  final bool isDark;

  const ZoomSurfaceColors({
    required this.bg,
    required this.surface,
    required this.card,
    required this.text,
    required this.sub,
    required this.divider,
    required this.accent,
    required this.isDark,
  });

  static ZoomSurfaceColors of(BuildContext context) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Keep Zoom's ultra-crisp neutral white canvas in light mode while
    // harmoniously honoring Sepia & Dark app themes.
    final isSepia = !isDark && c.bg.r > 0.9 && c.bg.b < 0.9;
    return ZoomSurfaceColors(
      bg: isDark
          ? const Color(0xFF141518)
          : isSepia
          ? c.bg
          : const Color(0xFFFFFFFF),
      surface: isDark
          ? const Color(0xFF1C1D22)
          : isSepia
          ? c.surface
          : const Color(0xFFFFFFFF),
      card: isDark
          ? const Color(0xFF25262D)
          : isSepia
          ? c.surfaceHigh
          : const Color(0xFFF3F4F6),
      text: isDark ? Colors.white : c.text,
      sub: isDark ? const Color(0xFF9EA2AB) : c.muted,
      divider: isDark
          ? const Color(0xFF2B2D35)
          : isSepia
          ? c.border
          : const Color(0xFFE6E8EC),
      accent: isDark ? ZoomPalette.blueBright : ZoomPalette.blue,
      isDark: isDark,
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
