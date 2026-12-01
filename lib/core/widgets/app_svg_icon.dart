import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Renders a theme-tinted SVG asset from `assets/icons/`.
class AppSvgIcon extends StatelessWidget {
  const AppSvgIcon(
    this.assetPath, {
    super.key,
    this.size = 20,
    this.color,
  });

  final String assetPath;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final effectiveColor =
        color ?? IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface;
    return SvgPicture.asset(
      assetPath,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(effectiveColor, BlendMode.srcIn),
    );
  }
}

/// Central registry of custom SVG icon paths.
abstract final class AppIcons {
  static const String quranLogo = 'assets/icons/quran_logo.svg';
  static const String homeNav = 'assets/icons/home_nav.svg';
  static const String quranNav = 'assets/icons/quran_nav.svg';
  static const String settingsGear = 'assets/icons/settings_gear.svg';
  static const String joinCode = 'assets/icons/join_code.svg';
  static const String calendarPlus = 'assets/icons/calendar_plus.svg';
  static const String micOn = 'assets/icons/mic_on.svg';
  static const String micOff = 'assets/icons/mic_off.svg';
  static const String cameraOn = 'assets/icons/camera_on.svg';
  static const String cameraOff = 'assets/icons/camera_off.svg';
  static const String screenShare = 'assets/icons/screen_share.svg';
  static const String screenShareStop = 'assets/icons/screen_share_stop.svg';
  static const String chatBubble = 'assets/icons/chat_bubble.svg';
  static const String participants = 'assets/icons/participants.svg';
  static const String endCall = 'assets/icons/end_call.svg';
  static const String shareLink = 'assets/icons/share_link.svg';
}

