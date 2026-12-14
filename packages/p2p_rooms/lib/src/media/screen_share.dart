import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Platform seam for OS foreground service (`mediaProjection`) and `getDisplayMedia`.
abstract interface class ScreenSharePlatform {
  /// Whether screen sharing is supported on this platform right now.
  bool get isSupported;

  /// Human-readable reason when [isSupported] is false (e.g. iOS ReplayKit extension).
  String? get unsupportedReason;

  /// Starts the Android `mediaProjection` foreground service before `getDisplayMedia`.
  Future<void> startForegroundService();

  /// Stops the Android `mediaProjection` foreground service.
  Future<void> stopForegroundService();

  /// Requests user consent and captures a display stream (single-use projection token).
  Future<MediaStream> getDisplayMedia();
}

/// Default `flutter_webrtc` implementation of [ScreenSharePlatform].
///
/// - Android: starts foreground service via injected callbacks, calls `getDisplayMedia`.
/// - iOS: disabled (`isSupported == false`) with explanation until ReplayKit
///   Broadcast Upload Extension is implemented as a dedicated milestone.
final class WebRtcScreenSharePlatform implements ScreenSharePlatform {
  WebRtcScreenSharePlatform({
    Future<void> Function()? onStartForegroundService,
    Future<void> Function()? onStopForegroundService,
    this.iosReplayKitConfigured = false,
  })  : _onStartForegroundService = onStartForegroundService,
        _onStopForegroundService = onStopForegroundService;

  final Future<void> Function()? _onStartForegroundService;
  final Future<void> Function()? _onStopForegroundService;

  /// Set to `true` only after adding the iOS ReplayKit Broadcast Upload
  /// Extension target and App Group entitlement in Xcode.
  final bool iosReplayKitConfigured;

  @override
  bool get isSupported =>
      kIsWeb ||
      defaultTargetPlatform != TargetPlatform.iOS ||
      iosReplayKitConfigured;

  @override
  String? get unsupportedReason => isSupported
      ? null
      : 'Screen sharing on iOS requires a ReplayKit Broadcast Upload Extension '
          'target (configure Xcode extension & App Group, then set '
          'iosReplayKitConfigured: true).';

  @override
  Future<void> startForegroundService() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await _onStartForegroundService?.call();
    }
  }

  @override
  Future<void> stopForegroundService() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await _onStopForegroundService?.call();
    }
  }

  @override
  Future<MediaStream> getDisplayMedia() =>
      navigator.mediaDevices.getDisplayMedia(<String, dynamic>{
        'video': <String, dynamic>{'frameRate': 15},
        'audio': false,
      });
}

/// Manages Android `MediaProjection` screen sharing with single-use consent,
/// foreground service lifecycle, and external system-chip `onStop` cleanup.
final class MeetingScreenShare {
  MeetingScreenShare({ScreenSharePlatform? platform})
      : _platform = platform ?? WebRtcScreenSharePlatform();

  final ScreenSharePlatform _platform;

  MediaStream? _stream;
  MediaStreamTrack? _videoTrack;
  bool _isSharing = false;
  bool _foregroundServiceActive = false;
  VoidCallback? _onExternalStop;

  bool get isSupported => _platform.isSupported;
  String? get unsupportedReason => _platform.unsupportedReason;
  bool get isSharing => _isSharing;
  bool get foregroundServiceActive => _foregroundServiceActive;
  MediaStream? get stream => _stream;
  MediaStreamTrack? get videoTrack => _videoTrack;

  /// Starts screen sharing (requires fresh consent per session on Android 14+).
  Future<MediaStreamTrack> start({VoidCallback? onStoppedExternally}) async {
    if (!_platform.isSupported) {
      throw UnsupportedError(
        _platform.unsupportedReason ?? 'Screen sharing is not supported',
      );
    }
    if (_isSharing && _videoTrack != null) {
      return _videoTrack!;
    }
    _onExternalStop = onStoppedExternally;

    await _platform.startForegroundService();
    _foregroundServiceActive = true;

    try {
      final stream = await _platform.getDisplayMedia();
      final tracks = stream.getVideoTracks();
      if (tracks.isEmpty) {
        await stream.dispose();
        throw StateError('getDisplayMedia produced no video track');
      }
      final track = tracks.first;
      _stream = stream;
      _videoTrack = track;
      _isSharing = true;

      // Android 14+ MediaProjection.onStop / system-chip stop fires track.onEnded.
      track.onEnded = () => unawaited(handleSystemStop());
      return track;
    } catch (_) {
      await _stopForegroundServiceSafely();
      rethrow;
    }
  }

  /// Handles external stop from the OS system chip (`MediaProjection.onStop`).
  Future<void> handleSystemStop() async {
    final wasSharing = _isSharing;
    await stop();
    if (wasSharing) {
      _onExternalStop?.call();
    }
  }

  /// Stops screen sharing and releases virtual display, tracks, and foreground service.
  Future<void> stop() async {
    final track = _videoTrack;
    final stream = _stream;
    _videoTrack = null;
    _stream = null;
    _isSharing = false;

    if (track != null) {
      track.onEnded = null;
      try {
        await track.stop();
      } catch (_) {}
    }
    if (stream != null) {
      try {
        await stream.dispose();
      } catch (_) {}
    }
    await _stopForegroundServiceSafely();
  }

  Future<void> _stopForegroundServiceSafely() async {
    if (!_foregroundServiceActive) return;
    _foregroundServiceActive = false;
    try {
      await _platform.stopForegroundService();
    } catch (_) {}
  }
}

