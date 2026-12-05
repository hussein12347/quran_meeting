import 'dart:ui';

import 'package:flutter/material.dart';

/// Shared frosted-glass pill/bar container for all Mushaf screens.
///
/// Uses genuine translucent glassmorphism (low opacity + 24px backdrop blur
/// + subtle theme-tinted sheen + luminous 1px border) so the Mushaf page
/// remains softly visible behind the floating controls while matching the
/// active app theme's [ColorScheme].
class MushafGlassPill extends StatelessWidget {
  const MushafGlassPill({
    super.key,
    required this.child,
    this.borderRadius = 26,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    this.forceDark = false,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final bool forceDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = forceDark || theme.brightness == Brightness.dark;

    final baseSurface = isDark
        ? Color.alphaBlend(
            colorScheme.primary.withValues(alpha: 0.08),
            const Color(0xFF121722),
          )
        : Color.alphaBlend(
            colorScheme.primary.withValues(alpha: 0.05),
            colorScheme.surface,
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(borderRadius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [
                      baseSurface.withValues(alpha: 0.64),
                      const Color(0xFF0B0F17).withValues(alpha: 0.50),
                    ]
                  : [
                      baseSurface.withValues(alpha: 0.72),
                      Colors.white.withValues(alpha: 0.46),
                    ],
            ),
            border: Border.all(
              color: isDark
                  ? colorScheme.primary.withValues(alpha: 0.24)
                  : Colors.white.withValues(alpha: 0.78),
              width: 1.15,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.08),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
              BoxShadow(
                color: colorScheme.primary.withValues(alpha: isDark ? 0.08 : 0.05),
                blurRadius: 16,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Thin vertical divider for separating logical control groups inside glass bars.
class MushafGlassDivider extends StatelessWidget {
  const MushafGlassDivider({super.key, this.forceDark = false});

  final bool forceDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = forceDark || theme.brightness == Brightness.dark;
    return Container(
      width: 1,
      height: 22,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: isDark
          ? Colors.white.withValues(alpha: 0.14)
          : theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
    );
  }
}

/// Theme-matched icon button with an optional subtle active pill backing.
class MushafGlassIconButton extends StatelessWidget {
  const MushafGlassIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.isActive = false,
    this.color,
    this.size = 20,
    this.forceDark = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool isActive;
  final Color? color;
  final double size;
  final bool forceDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = forceDark || theme.brightness == Brightness.dark;
    final defaultFg = isDark ? Colors.white : colorScheme.onSurface;
    final effectiveColor =
        color ?? (isActive ? colorScheme.primary : defaultFg);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: isActive
            ? colorScheme.primary.withValues(alpha: isDark ? 0.22 : 0.13)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(
              icon,
              size: size,
              color: onPressed == null
                  ? defaultFg.withValues(alpha: 0.35)
                  : effectiveColor,
            ),
          ),
        ),
      ),
    );
  }
}

/// Animated floating glass bar wrapper that slides and fades cleanly
/// without intercepting page swipes when hidden.
class MushafFloatingChromeSlot extends StatelessWidget {
  const MushafFloatingChromeSlot({
    super.key,
    required this.visible,
    required this.fromTop,
    required this.child,
    this.maxWidth = 860,
  });

  final bool visible;
  final bool fromTop;
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible
            ? Offset.zero
            : Offset(0, fromTop ? -1.4 : 1.5),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: visible ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 180),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating glass button shown in the corner when bars are hidden.
class MushafReopenChromeButton extends StatelessWidget {
  const MushafReopenChromeButton({
    super.key,
    required this.onTap,
    this.tooltip = 'إظهار الشريطين',
    this.forceDark = false,
  });

  final VoidCallback onTap;
  final String tooltip;
  final bool forceDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = forceDark || theme.brightness == Brightness.dark;
    final fg = isDark ? Colors.white : theme.colorScheme.onSurface;

    return MushafGlassPill(
      borderRadius: 24,
      padding: const EdgeInsets.all(4),
      forceDark: forceDark,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(Icons.keyboard_arrow_down_rounded, color: fg, size: 22),
          ),
        ),
      ),
    );
  }
}
