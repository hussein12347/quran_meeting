import 'dart:async';

import 'package:flutter/services.dart';

import '../../core/platform_utils.dart';

/// The bars of the phone, with the clock and the battery above and the buttons
/// below. They stay where they are, as in any other app, except over the open
/// Mushaf: a page has the whole screen.
abstract final class SystemBars {
  static void show() {
    if (!PlatformCapabilities.isMobile) return;
    // Android 9 and older only know the first of these. Later ones draw the
    // page behind the bars with the second.
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: SystemUiOverlay.values,
      ),
    );
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  }

  static void hide() {
    if (!PlatformCapabilities.isMobile) return;
    unawaited(
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
  }

  /// Icons that can be read on a [isDark] page. Up to Android 14 the bar below
  /// has the color of ours above it; later ones show the page behind it.
  static SystemUiOverlayStyle style({
    required bool isDark,
    required Color below,
  }) {
    final icons = isDark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: const Color(0x00000000),
      statusBarIconBrightness: icons,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light, // iOS
      systemNavigationBarColor: below,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarContrastEnforced: false,
    );
  }
}

/// A light tick under the finger, for what the others in a meeting notice.
abstract final class UiTouch {
  static void tick() => unawaited(HapticFeedback.lightImpact());
}
