import 'dart:async';
import 'package:flutter/foundation.dart';
import 'maglis_controller.dart';
import 'network/maglis_platform.dart';

/// What a meeting does while the app is in the background on a phone: the camera
/// is off and the others send no pictures, and a room nobody else is in closes
/// after 10 minutes. Android also mutes the microphone and shows a reminder,
/// unless this build may keep the call going.
/// Never used on desktop and web, where switching windows changes nothing.
class MaglisLifecycle {
  static const Duration _aloneLimit = Duration(minutes: 10);

  final MaglisController _maglis;
  Timer? _awayTimer;
  Timer? _aloneTimer;
  DateTime? _pausedAt;
  DateTime? _aloneSince;
  bool _autoMuted = false;
  bool _autoVideoOff = false;
  bool _isReminding = false;
  bool _isCallKept = false;

  MaglisLifecycle({MaglisController? maglis})
      : _maglis = maglis ?? MaglisController.instance {
    _maglis.sessionListenable.addListener(_watchSession);
    MaglisPlatform.onLeaveAsked = _leave;
  }

  void _leave() => unawaited(_maglis.leaveSession());

  bool get _isAlone => _maglis.inSession && _maglis.participantCount <= 1;

  void onPaused() {
    _pausedAt = DateTime.now();
    _watchSession();
  }

  /// Also for a meeting that was still being joined when the app was minimized.
  void _watchSession() {
    if (_pausedAt == null) return;
    if (!_maglis.inSession) {
      _awayTimer?.cancel();
      _awayTimer = null;
      _hideReminder();
    } else {
      // Debounced, so quick system sheets (share, permissions) change nothing.
      // Kept once done: swiped away, the reminder stays away.
      _awayTimer ??= Timer(const Duration(milliseconds: 1500), _onAway);
    }
    _watchForOthers();
  }

  Future<void> _onAway() async {
    if (_pausedAt == null || !_maglis.inSession) return;
    _maglis.isAppVisible = false;
    // The system takes the camera away from an app nobody sees, and the others
    // would keep looking at the last picture.
    if (_maglis.isVideoWanted) {
      _autoVideoOff = true;
      unawaited(_maglis.setVideoEnabled(false));
    }
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final pausedAt = _pausedAt;
    _isCallKept = await MaglisPlatform.keepsCallGoing();
    if (_pausedAt != pausedAt || !_maglis.inSession) {
      _isCallKept = false;
      return;
    }
    if (_isCallKept) return;
    _isReminding = true;
    unawaited(MaglisPlatform.showReminder(onLeave: _leave));
    if (_maglis.isMicMuted) return;
    _autoMuted = true;
    unawaited(_maglis.setMicMuted(true));
  }

  void onResumed() {
    final pausedAt = _pausedAt, aloneSince = _aloneSince;
    final now = DateTime.now();
    final wasAway = pausedAt != null &&
        now.difference(pausedAt) >= const Duration(seconds: 3);
    // Whoever was muted by the host meanwhile stays muted.
    final unmute = _autoMuted && !_maglis.isMutedByHost;
    // Also when the app was frozen before it could switch the camera off.
    final reopen = _autoVideoOff || (wasAway && _maglis.isVideoWanted);
    final wasKept = _isCallKept;
    reset();
    if (!_maglis.inSession) return;
    // Timers may not have run while the system had the app frozen.
    if (_isAlone &&
        aloneSince != null &&
        now.difference(aloneSince) >= _aloneLimit) {
      unawaited(_maglis.leaveSession());
      return;
    }
    if (reopen) unawaited(_reopenCamera());
    if (wasKept) return; // Nothing was interrupted.
    if (defaultTargetPlatform != TargetPlatform.android) {
      unawaited(MaglisPlatform.applyPreferredSpeaker());
    } else if (unmute || wasAway) {
      // Only after a real pause: this would glitch the audio on quick overlays.
      // None waits for another: the audio system does not always answer.
      if (unmute) unawaited(_maglis.setMicMuted(false));
      _maglis.retryConnections();
      unawaited(MaglisPlatform.initAudio());
    }
  }

  Future<void> _reopenCamera() async {
    if (_maglis.isVideoWanted) await _maglis.setVideoEnabled(false);
    await _maglis.setVideoEnabled(true);
  }

  void _watchForOthers() {
    if (!_isAlone) {
      _aloneTimer?.cancel();
      _aloneTimer = null;
      _aloneSince = null;
    } else if (_aloneTimer == null) {
      _aloneSince = DateTime.now();
      _aloneTimer = Timer(_aloneLimit, () {
        if (_pausedAt != null && _isAlone) unawaited(_maglis.leaveSession());
      });
    }
  }

  void _hideReminder() {
    if (!_isReminding) return;
    _isReminding = false;
    unawaited(MaglisPlatform.hideReminder());
  }

  /// Forgets the pause, e.g. because the meeting ended.
  void reset() {
    _hideReminder();
    _maglis.isAppVisible = true;
    _awayTimer?.cancel();
    _aloneTimer?.cancel();
    _awayTimer = _aloneTimer = null;
    _pausedAt = _aloneSince = null;
    _autoMuted = _autoVideoOff = _isCallKept = false;
  }

  void dispose() {
    reset();
    _maglis.sessionListenable.removeListener(_watchSession);
  }
}
