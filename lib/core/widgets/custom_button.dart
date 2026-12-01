import 'package:flutter/material.dart';
import 'package:quran_meeting/core/widgets/app_svg_icon.dart';

class CustomButton extends StatelessWidget {
  const CustomButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
    this.svgAsset,
    this.isLoading = false,
    this.isOutlined = false,
    this.isExpanded = true,
    this.width,
    this.height = 50,
    this.borderRadius = 14,
    this.backgroundColor,
    this.foregroundColor,
  });

  final String text;
  final VoidCallback? onPressed;
  final IconData? icon;
  final String? svgAsset;
  final bool isLoading;
  final bool isOutlined;
  final bool isExpanded;
  final double? width;
  final double? height;
  final double borderRadius;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final effectiveOnPressed = isLoading ? null : onPressed;

    final child = isLoading
        ? SizedBox(
            height: 20,
            width: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              valueColor: AlwaysStoppedAnimation<Color>(
                isOutlined
                    ? (foregroundColor ?? colorScheme.primary)
                    : (foregroundColor ?? colorScheme.onPrimary),
              ),
            ),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (svgAsset != null) ...[
                AppSvgIcon(
                  svgAsset!,
                  size: 19,
                  color: isOutlined
                      ? (foregroundColor ?? colorScheme.primary)
                      : (foregroundColor ?? colorScheme.onPrimary),
                ),
                const SizedBox(width: 8),
              ] else if (icon != null) ...[
                Icon(icon, size: 20),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  text,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
            ],
          );

    final button = isOutlined
        ? OutlinedButton(
            onPressed: effectiveOnPressed,
            style: OutlinedButton.styleFrom(
              foregroundColor: foregroundColor ?? colorScheme.primary,
              backgroundColor: backgroundColor,
              side: BorderSide(
                color: (foregroundColor ?? colorScheme.primary).withValues(
                  alpha: effectiveOnPressed == null ? 0.2 : 0.45,
                ),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(borderRadius),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              textStyle: theme.textTheme.labelLarge?.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: child,
          )
        : ElevatedButton(
            onPressed: effectiveOnPressed,
            style: ElevatedButton.styleFrom(
              backgroundColor: backgroundColor ?? colorScheme.primary,
              foregroundColor: foregroundColor ?? colorScheme.onPrimary,
              disabledBackgroundColor: colorScheme.onSurface.withValues(
                alpha: 0.12,
              ),
              disabledForegroundColor: colorScheme.onSurface.withValues(
                alpha: 0.38,
              ),
              elevation: 0,
              shadowColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(borderRadius),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              textStyle: theme.textTheme.labelLarge?.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: child,
          );

    return SizedBox(
      width: width ?? (isExpanded ? double.infinity : null),
      height: height,
      child: button,
    );
  }
}

