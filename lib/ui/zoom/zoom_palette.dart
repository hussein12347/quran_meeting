import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../meeting/meeting_store.dart';
import '../design/ui_style.dart';

/// Warm eye-comfort Zoom Workplace palette tokens.
///
/// The active meeting window stays dark in every app theme so video feeds and
/// the green active-speaker outline stay crisp and unmistakable, without the
/// harsh pure-black canvas of older versions.
abstract final class ZoomPalette {
  // Brand & quick-action colors (Zoom Workplace)
  static const Color blue = Color(0xFF2B7CE9);
  static const Color blueDeep = Color(0xFF1E63C7);

  /// Links and subtle controls on dark meeting surfaces.
  static const Color blueBright = Color(0xFF6FB0FF);
  static const Color orange = Color(0xFFE86F3A);
  static const Color orangeDeep = Color(0xFFC95626);

  /// Zoom's iconic bright emerald Share slot — repurposed for the Mushaf button.
  static const Color mushafTeal = Color(0xFF16A36D);
  static const Color mushafTealDeep = Color(0xFF0F8257);

  static const Color endRed = Color(0xFFD9383A);
  static const Color endRedPressed = Color(0xFFB62B2D);
  static const Color mutedRed = Color(0xFFEF5350);
  static const Color speakingGreen = Color(0xFF2ECC71);
  static const Color shieldGreen = Color(0xFF2ECC71);
  static const Color handAmber = Color(0xFFFBBF24);

  // Warm eye-comfort meeting window chrome.
  static const Color stageBg = Color(0xFF14161B);
  static const Color stageElevated = Color(0xFF1E222B);
  static const Color barBg = Color(0xFF1A1D24);
  static const Color barGlass = Color(0xD91A1D24);
  static const Color controlFill = Color(0xFF282D38);
  static const Color controlMutedFill = Color(0x33E5484D);

  // Legacy aliases kept so locked widgets outside this folder keep compiling.
  static const Color chromeBar = barBg;
  static const Color chromeBorder = Color(0xFF2B303C);
  static const Color tileBg = stageElevated;
  static const Color tileBorder = Color(0xFF2B303C);
  static const Color sheetBg = Color(0xFF1A1D24);
  static const Color pillBg = controlFill;

  /// Muted mic / video-off control fill and icon color (Zoom dark style).
  static const Color offFill = controlFill;
  static const Color offInk = mutedRed;

  static const Color textPrimary = Color(0xFFF3F4F6);
  static const Color textSecondary = Color(0xFFA7B0BE);
  static const Color textMuted = textSecondary;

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
  final Color divider;
  final Color accent;
  final Color hairline;
  final Color textMuted;
  final bool isDark;

  const ZoomSurfaceColors({
    required this.bg,
    required this.surface,
    required this.card,
    required this.text,
    required this.sub,
    required this.divider,
    required this.accent,
    required this.hairline,
    required this.textMuted,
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
        divider: c.border,
        accent: ZoomPalette.blue,
        hairline: c.border,
        textMuted: c.muted,
        isDark: false,
      );
    }
    if (isDark) {
      const text = Color(0xFFF3F4F6);
      const muted = Color(0xFFA7B0BE);
      const hairline = Color(0xFF2B303C);
      return const ZoomSurfaceColors(
        bg: Color(0xFF14161B),
        surface: Color(0xFF1A1D24),
        card: Color(0xFF1E222B),
        text: text,
        sub: muted,
        divider: hairline,
        accent: ZoomPalette.blueBright,
        hairline: hairline,
        textMuted: muted,
        isDark: true,
      );
    }
    const text = Color(0xFF1B1F26);
    const muted = Color(0xFF5F6877);
    const hairline = Color(0xFFE4E7EE);
    return const ZoomSurfaceColors(
      bg: Color(0xFFF5F6F8),
      surface: Color(0xFFFFFFFF),
      card: Color(0xFFFFFFFF),
      text: text,
      sub: muted,
      divider: hairline,
      accent: ZoomPalette.blue,
      hairline: hairline,
      textMuted: muted,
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
