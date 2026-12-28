import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_state.dart';
import '../../meeting/meeting_store.dart';
import '../design/ui_style.dart';

/// The colors of the meeting window. It stays dark in every app theme, so that
/// faces stand out: a soft charcoal like Zoom's own since its redesign of
/// December 2025, not black, and no ink is pure white. Every ink keeps at least
/// 4.5:1 on every surface here, which `theme_comfort_test.dart` checks.
///
/// Each hue has one meaning, as on the page of the Mushaf: green is a voice or
/// the Mushaf, amber a raised hand or trouble, red off or leaving, and blue
/// whatever else can be pressed.
abstract final class ZoomPalette {
  // Surfaces, from the back to the front.
  static const Color stageBg = Color(0xFF14161A);
  static const Color barBg = Color(0xFF1B1E23);
  static const Color barGlass = Color(0xF51B1E23);
  static const Color tileBg = Color(0xFF22262D);
  static const Color controlFill = Color(0xFF2A2E36);

  /// A small tile, which may lie on a large one.
  static const Color tileRaised = Color(0xFF2B3038);
  static const Color tileBorder = Color(0xFF343A44);
  static const Color hairline = Color(0x1FE6E9EF);

  /// Behind a name or a mark on a picture, whatever the picture shows.
  static const Color scrim = Color(0xB3101216);

  // Inks.
  static const Color textPrimary = Color(0xFFE6E9EF);
  static const Color textSecondary = Color(0xFFA3ABB8);

  /// Links and the main buttons, with [onAccent] on them.
  static const Color accent = Color(0xFF8AB4F8);
  static const Color onAccent = Color(0xFF0B2348);

  static const Color mushaf = Color(0xFF5CC98B);
  static const Color speakingGreen = Color(0xFF4CC38A);

  /// On [mushaf] and on [speakingGreen].
  static const Color onGreen = Color(0xFF0C2417);

  static const Color handAmber = Color(0xFFF0C060);
  static const Color onAmber = Color(0xFF2A1D00);

  /// The microphone or the camera is off, or something cannot be undone.
  static const Color mutedRed = Color(0xFFF28B82);

  // Fills for a white ink.
  static const Color endRed = Color(0xFFD13B3B);
  static const Color deepGreen = Color(0xFF23774F);
  static const Color deepAmber = Color(0xFF9A5B12);

  /// What is written on one of the fills above.
  static Color inkOn(Color fill) => switch (fill) {
    accent => onAccent,
    mushaf || speakingGreen => onGreen,
    handAmber => onAmber,
    endRed || deepGreen || deepAmber => Colors.white,
    _ => textPrimary,
  };

  /// Calm enough for a whole tile, and readable with white initials.
  static const List<Color> avatarColors = [
    Color(0xFF3E6FB5),
    Color(0xFF2F7D5B),
    Color(0xFF7560B0),
    Color(0xFFA65278),
    Color(0xFF8F6A24),
    Color(0xFF2B7A80),
    Color(0xFF5A66B0),
    Color(0xFFA8544A),
  ];

  /// The same for one person on every screen. It follows the name, as the ID is
  /// a new one in every meeting, and the ID only of those who gave no name.
  static Color avatarColorFor({required String id, required String name}) {
    final cleaned = name.trim().toLowerCase();
    var hash = 0;
    for (final unit in (cleaned.isEmpty ? id : cleaned).codeUnits) {
      hash = (hash * 31 + unit) & 0x7FFFFFFF;
    }
    return avatarColors[hash % avatarColors.length];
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
/// gradient `backgroundBuilder`, so a red, blue or dark button always shows its
/// true solid color.
class ZoomSolidButton extends StatelessWidget {
  final Color backgroundColor;

  /// White or nearly black where it is not given, whichever reads better.
  final Color? foregroundColor;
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
    this.foregroundColor,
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
    final Color ink = foregroundColor ?? UiStyleInk.on(backgroundColor);
    final Color fg = enabled
        ? ink
        : (disabledForegroundColor ?? ink.withValues(alpha: 0.6));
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

/// The colors of the start page and of the sheets before a meeting: those of
/// the app theme, under the names these pages use.
class ZoomSurfaceColors {
  final Color bg;
  final Color surface;
  final Color card;
  final Color text;
  final Color sub;
  final Color accent;
  final Color onAccent;

  /// Behind a quiet button or an icon in [accent].
  final Color tint;
  final Color green;
  final Color red;
  final Color hairline;

  ZoomSurfaceColors._(ThemeColors c, AppTheme theme)
    : bg = c.bg,
      surface = c.surface,
      card = c.surfaceHigh,
      text = c.text,
      sub = c.muted,
      accent = c.primary,
      onAccent = c.onPrimary,
      tint = Color.alphaBlend(
        switch (theme) {
          AppTheme.white => c.primary.withValues(alpha: 0.12),
          // Blue on warm paper makes a grey that looks switched off.
          AppTheme.sepia => c.text.withValues(alpha: 0.10),
          AppTheme.black => c.primary.withValues(alpha: 0.18),
        },
        c.bg,
      ),
      green = c.green,
      red = c.red,
      hairline = c.border;

  static ZoomSurfaceColors of(BuildContext context) =>
      ZoomSurfaceColors._(context.colors, AppState.instance.theme);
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
