import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Makes the device ring: on Android with its own ringtone, as loud as its
/// owner has set it, on an iPhone with an alert sound. A computer beeps, and a
/// website only shows the call.
abstract final class FriendRing {
  static const MethodChannel _channel =
      MethodChannel('com.recitequran.app/friend_ring');
  static Timer? _repeat;

  static void start() {
    if (_repeat != null) return;
    if (_isAndroid) unawaited(_ask('start'));
    _repeat = Timer.periodic(const Duration(seconds: 2), (_) => _beep());
    _beep();
  }

  static void stop() {
    if (_repeat == null) return;
    _repeat?.cancel();
    _repeat = null;
    if (_isAndroid) unawaited(_ask('stop'));
  }

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get _isIOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static void _beep() {
    if (_isIOS) {
      unawaited(_ask('beep'));
    } else if (!_isAndroid) {
      unawaited(SystemSound.play(SystemSoundType.alert).catchError((_) {}));
    }
  }

  static Future<void> _ask(String method) async {
    try {
      await _channel.invokeMethod<void>(method);
    } catch (_) {} // The call is on the screen as well.
  }
}
