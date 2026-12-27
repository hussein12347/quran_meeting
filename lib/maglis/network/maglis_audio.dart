import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'maglis_media_helper.dart';
import 'maglis_platform.dart';

/// The one microphone every link shares, and the volume of every voice heard.
class MaglisAudio {
  MediaStream? _microphone;
  Future<MediaStream?>? _opening;
  bool _muted = false;
  bool _interrupted = false;
  bool _reciting = false;
  bool _closed = false;

  /// Whether the open microphone filters out what the loudspeaker plays.
  bool _cancelsEcho = true;
  bool _wasSilent = false;

  /// [isSilent] is another one now.
  VoidCallback? onSilenceChanged;

  /// [microphone] is another one now. The one before ends when this completes.
  Future<void> Function()? onMicrophoneReplaced;

  final Map<String, MediaStreamTrack> _voices = {};
  final Map<String, RTCVideoRenderer> _webPlayers = {};

  final Future<bool> Function() _hasHeadphones;

  MaglisAudio({
    Future<bool> Function() hasHeadphones = MaglisPlatform.hasExternalAudioDevice,
  }) : _hasHeadphones = hasHeadphones {
    MaglisPlatform.speakerNotifier.addListener(_applyVolume);
    MaglisPlatform.hasExternalOutputNotifier.addListener(_onOutputChanged);
    MaglisPlatform.onAudioInterrupted = (interrupted) {
      _interrupted = interrupted;
      _applyMicrophone();
    };
  }

  bool get isMuted => _muted;

  /// Nobody is to hear anything of the microphone.
  bool get isSilent => _muted || _interrupted;

  static bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// The microphone, while it is open.
  MediaStream? get microphone => _microphone;

  /// Returns null when there is none to use.
  Future<MediaStream?> openMicrophone() async =>
      _microphone ?? await (_opening ??= _open());

  static Future<MediaStream?> _capture({required bool cancelsEcho}) async {
    for (final constraints in [
      MaglisMediaHelper.buildAudioConstraints(useEchoCancellation: cancelsEcho),
      const {'audio': true, 'video': false},
    ]) {
      try {
        return await navigator.mediaDevices.getUserMedia(constraints);
      } catch (_) {}
    }
    return null;
  }

  Future<MediaStream?> _open() async {
    try {
      if (!await MaglisMediaHelper.preflightDesktopMediaDevices()) return null;
      _cancelsEcho = !await _hasHeadphones();
      final stream = await _capture(cancelsEcho: _cancelsEcho);
      if (_closed) {
        await _release(stream);
        return null;
      }
      _microphone = stream;
      _applyMicrophone();
      return stream;
    } finally {
      _opening = null;
    }
  }

  void _onOutputChanged() {
    _applyVolume();
    if (!_cancelsEcho && !MaglisPlatform.hasExternalOutput) {
      unawaited(_cancelEcho());
    }
  }

  /// The headphones were unplugged. From the loudspeaker everyone would hear
  /// themselves, and only a newly opened microphone filters that out.
  Future<void> _cancelEcho() async {
    await _opening; // It may have been asked for with the headphones still in.
    final old = _microphone;
    if (old == null || _closed || _cancelsEcho) return;
    _cancelsEcho = true; // One at a time.
    final stream = await _capture(cancelsEcho: true);
    if (stream == null || _closed || _microphone != old) {
      _cancelsEcho = stream != null;
      return _release(stream);
    }
    _microphone = stream;
    _applyMicrophone();
    try {
      await onMicrophoneReplaced?.call().timeout(const Duration(seconds: 5));
    } catch (_) {}
    await _release(old);
  }

  set isMuted(bool value) {
    _muted = value;
    _applyMicrophone();
  }

  /// Only silences what this meeting sends. `Helper.setMicrophoneMute` would
  /// mute the whole Android phone, for every app and our own recording too.
  void _applyMicrophone() {
    for (final track in _microphone?.getAudioTracks() ?? const []) {
      track.enabled = !isSilent;
    }
    if (isSilent == _wasSilent) return;
    _wasSilent = isSilent;
    onSilenceChanged?.call();
  }

  set isReciting(bool value) {
    _reciting = value;
    _applyVolume();
  }

  /// While reciting on a phone's own loudspeaker the others play softly, so
  /// echo cancellation never clips the recitation.
  double get _volume {
    if (!_isMobile) return MaglisPlatform.isSpeakerOn ? 1 : 0;
    final soften = _reciting &&
        MaglisPlatform.isSpeakerOn &&
        !MaglisPlatform.hasExternalOutput;
    return soften ? 0.15 : 1;
  }

  void _applyVolume() => _voices.values.forEach(_play);

  void _play(MediaStreamTrack track) {
    final volume = _volume;
    track.enabled = volume > 0;
    if (!kIsWeb) {
      unawaited(Helper.setVolume(volume, track).catchError((_) {}));
    }
  }

  void addVoice(String peerId, RTCTrackEvent event) {
    _voices[peerId] = event.track;
    _play(event.track);
    if (kIsWeb) unawaited(_playOnWeb(peerId, event.streams.firstOrNull));
  }

  void removeVoice(String peerId) {
    _voices.remove(peerId)?.enabled = false;
    final player = _webPlayers.remove(peerId);
    player?.srcObject = null;
    unawaited(player?.dispose());
  }

  Future<void> _playOnWeb(String peerId, MediaStream? stream) async {
    if (stream == null) return;
    final player = _webPlayers[peerId] ??= RTCVideoRenderer();
    await player.initialize();
    if (_webPlayers[peerId] == player) player.srcObject = stream;
  }

  static Future<void> _release(MediaStream? stream) async {
    for (final track in stream?.getTracks() ?? const <MediaStreamTrack>[]) {
      await track.stop();
    }
    await stream?.dispose();
  }

  Future<void> dispose() async {
    _closed = true;
    MaglisPlatform.speakerNotifier.removeListener(_applyVolume);
    MaglisPlatform.hasExternalOutputNotifier.removeListener(_onOutputChanged);
    MaglisPlatform.onAudioInterrupted = null;
    List.of(_voices.keys).forEach(removeVoice);
    final stream = _microphone;
    _microphone = null;
    try {
      await _release(stream);
    } catch (_) {}
  }
}
