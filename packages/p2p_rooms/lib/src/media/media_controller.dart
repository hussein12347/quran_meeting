import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../config/media_config.dart';
import '../errors/p2p_exception.dart';
import '../services/share_models.dart';
import 'media_backend.dart';

/// A screen capture started by [MediaController.startScreenCapture].
final class MediaScreenCapture implements MediaCapture {
  MediaScreenCapture._(this.stream, this.video, this.audio, this._ended);

  /// Stream holding the capture tracks.
  @override
  final MediaStream stream;

  /// Screen video track.
  @override
  final MediaStreamTrack video;

  /// System or tab audio, when captured.
  @override
  final MediaStreamTrack? audio;

  final Completer<void> _ended;

  @override
  String get streamId => stream.id;

  @override
  bool get hasAudio => audio != null;

  @override
  int? get width => _dimension('width');

  @override
  int? get height => _dimension('height');

  @override
  Future<void> get ended => _ended.future;

  int? _dimension(String key) {
    try {
      final value = video.getSettings()[key];
      return value is num && value > 0 ? value.round() : null;
    } catch (_) {
      return null;
    }
  }
}

/// Owns the local microphone and camera tracks.
///
/// The controller is independent of rooms: it captures and exposes tracks,
/// and a room attaches them to its peer connections.
final class MediaController implements MediaBackend {
  /// Creates a controller using [config] as the initial preferences.
  MediaController(MediaConfig config)
      : _audioConfig = config.audio,
        _videoConfig = config.video;

  AudioConfig _audioConfig;
  VideoConfig _videoConfig;
  MediaStream? _stream;
  MediaStreamTrack? _audio;
  MediaStreamTrack? _video;
  bool _audioMuted = false;
  final Map<String, MediaStream> _captured = <String, MediaStream>{};
  final StreamController<P2PException> _failures =
      StreamController<P2PException>.broadcast();
  StreamController<void>? _deviceChanges;
  bool _deviceChangeHookInstalled = false;

  /// Stream holding the local tracks; attach it to a renderer for preview.
  @override
  MediaStream? get stream => _stream;

  /// Whether a microphone track exists.
  @override
  bool get audioEnabled => _audio != null;

  /// Whether the microphone track is muted.
  @override
  bool get audioMuted => _audioMuted;

  /// Whether a camera track exists.
  @override
  bool get videoEnabled => _video != null;

  /// Current microphone track.
  @override
  MediaStreamTrack? get audioTrack => _audio;

  /// Current camera track.
  @override
  MediaStreamTrack? get videoTrack => _video;

  /// Current video preferences.
  @override
  VideoConfig get videoConfig => _videoConfig;

  /// Track failures (device unplugged, capture stopped by the OS).
  @override
  Stream<P2PException> get failures => _failures.stream;

  /// Fires when the set of media devices changes (a headset or camera was
  /// plugged in or removed), so the application can refresh its device list.
  ///
  /// This uses the single `ondevicechange` callback of the platform, so the
  /// application should listen here instead of setting that callback itself.
  /// On platforms without device-change notifications the stream simply
  /// stays silent.
  @override
  Stream<void> get deviceChanges {
    // Closed in [dispose].
    // ignore: close_sinks
    final controller = _deviceChanges ??= StreamController<void>.broadcast(
      onListen: _installDeviceChangeHook,
    );
    return controller.stream;
  }

  void _installDeviceChangeHook() {
    if (_deviceChangeHookInstalled) return;
    _deviceChangeHookInstalled = true;
    try {
      navigator.mediaDevices.ondevicechange = (dynamic _) {
        final controller = _deviceChanges;
        if (controller != null && !controller.isClosed) controller.add(null);
      };
    } catch (error) {
      _reportFailure('Device change notifications are unavailable: $error');
    }
  }

  final List<MediaScreenCapture> _screens = <MediaScreenCapture>[];

  /// Starts capturing the screen (or a window, or a browser tab).
  ///
  /// On the web and on Android the platform shows its own consent dialog; on
  /// desktop pass the `sourceId` of a source listed by `ScreenSources`, or
  /// leave it null for the system picker where there is one.
  @override
  Future<MediaScreenCapture> startScreenCapture(
      ScreenCaptureOptions options) async {
    options.validate();
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        options.fullScreenOnly) {
      try {
        await Helper.requestCapturePermission(fullScreenOnly: true);
      } catch (error) {
        throw P2PException(P2PErrorCode.permissionDenied,
            'Screen capture permission was not granted',
            cause: error);
      }
    }
    final Object video;
    if (kIsWeb) {
      video = <String, dynamic>{'frameRate': options.frameRate};
    } else if (options.sourceId != null) {
      video = <String, dynamic>{
        'deviceId': <String, dynamic>{'exact': options.sourceId},
        'mandatory': <String, dynamic>{'frameRate': options.frameRate.toDouble()},
      };
    } else {
      video = true;
    }
    final MediaStream captured;
    try {
      captured = await navigator.mediaDevices.getDisplayMedia(<String, dynamic>{
        'video': video,
        'audio': options.includeAudio,
      });
    } catch (error) {
      final text = error.toString().toLowerCase();
      final denied = text.contains('permission') ||
          text.contains('notallowed') ||
          text.contains('denied') ||
          text.contains("didn't give");
      throw P2PException(
        denied ? P2PErrorCode.permissionDenied : P2PErrorCode.mediaFailure,
        denied
            ? 'Screen capture was not allowed'
            : 'Could not start the screen capture',
        cause: error,
      );
    }
    final videos = captured.getVideoTracks();
    if (videos.isEmpty) {
      await captured.dispose();
      throw const P2PException(
          P2PErrorCode.mediaFailure, 'No screen video track was produced');
    }
    final audios = captured.getAudioTracks();
    final ended = Completer<void>();
    void finish() {
      if (!ended.isCompleted) ended.complete();
    }

    videos.first.onEnded = finish;
    final capture = MediaScreenCapture._(
        captured, videos.first, audios.isEmpty ? null : audios.first, ended);
    _screens.add(capture);
    return capture;
  }

  /// Stops and releases a capture.
  @override
  Future<void> stopScreenCapture(MediaCapture capture) async {
    _screens.remove(capture);
    capture.video.onEnded = null;
    for (final track in <MediaStreamTrack?>[capture.video, capture.audio]) {
      if (track == null) continue;
      try {
        await track.stop();
      } catch (_) {}
    }
    try {
      await capture.stream.dispose();
    } catch (_) {}
  }

  Future<MediaStream> _ensureStream() async =>
      _stream ??= await createLocalMediaStream('p2p-local');

  /// Starts capturing audio.
  @override
  Future<MediaStreamTrack> startAudio({String? deviceId}) async {
    final existing = _audio;
    if (existing != null) return existing;
    if (deviceId != null) _audioConfig = _audioConfig.withDevice(deviceId);
    final track = await _captureTrack(
        <String, dynamic>{'audio': _audioConfig.toConstraints(), 'video': false},
        audio: true);
    track.onEnded = () => _reportFailure('Audio track ended unexpectedly');
    await (await _ensureStream()).addTrack(track);
    track.enabled = !_audioMuted;
    _audio = track;
    return track;
  }

  /// Stops capturing audio and releases the microphone.
  @override
  Future<MediaStreamTrack?> stopAudio() async {
    final track = _audio;
    if (track == null) return null;
    _audio = null;
    await _release(track);
    return track;
  }

  /// Mutes or unmutes the microphone without renegotiation.
  @override
  void setAudioMuted(bool muted) {
    _audioMuted = muted;
    _audio?.enabled = !muted;
  }

  /// Starts capturing video.
  @override
  Future<MediaStreamTrack> startVideo({VideoConfig? config}) async {
    final existing = _video;
    if (existing != null) return existing;
    if (config != null) _videoConfig = config;
    _videoConfig.validate();
    final track = await _captureTrack(<String, dynamic>{
      'audio': false,
      'video': _videoConfig.toConstraints(),
    }, audio: false);
    track.onEnded = () => _reportFailure('Video track ended unexpectedly');
    await (await _ensureStream()).addTrack(track);
    _video = track;
    return track;
  }

  /// Stops capturing video and releases the camera.
  @override
  Future<MediaStreamTrack?> stopVideo() async {
    final track = _video;
    if (track == null) return null;
    _video = null;
    await _release(track);
    return track;
  }

  /// Captures a new video track with [config]; the caller must swap it into
  /// the peer connections (see [MediaController.replaceVideo]).
  @override
  Future<MediaStreamTrack> replaceVideo(VideoConfig config) async {
    config.validate();
    final previous = _video;
    _videoConfig = config;
    final track = await _captureTrack(<String, dynamic>{
      'audio': false,
      'video': config.toConstraints(),
    }, audio: false);
    track.onEnded = () => _reportFailure('Video track ended unexpectedly');
    await (await _ensureStream()).addTrack(track);
    _video = track;
    if (previous != null) await _release(previous);
    return track;
  }

  /// Lists capture and playback devices.
  @override
  Future<List<MediaDeviceInfo>> devices() =>
      navigator.mediaDevices.enumerateDevices();

  /// Routes capture to [deviceId].
  ///
  /// Native plugins switch the live input in place and this returns null. In a
  /// browser there is no such call, so the microphone is captured again from
  /// the new device and the new track is returned for the caller to publish.
  @override
  Future<MediaStreamTrack?> selectAudioInput(String deviceId) async {
    if (!kIsWeb) {
      await Helper.selectAudioInput(deviceId);
      _audioConfig = _audioConfig.withDevice(deviceId);
      return null;
    }
    _audioConfig = _audioConfig.withDevice(deviceId);
    final previous = _audio;
    if (previous == null) return null;
    final track = await _captureTrack(<String, dynamic>{
      'audio': _audioConfig.toConstraints(),
      'video': false,
    }, audio: true);
    track.onEnded = () => _reportFailure('Audio track ended unexpectedly');
    track.enabled = !_audioMuted;
    await (await _ensureStream()).addTrack(track);
    _audio = track;
    await _release(previous);
    return track;
  }

  /// Routes playback to [deviceId] on Android, macOS and Windows.
  ///
  /// Browsers cannot route playback globally; attach the remote stream to a
  /// renderer and call `RTCVideoRenderer.audioOutput(deviceId)` instead.
  @override
  Future<void> selectAudioOutput(String deviceId) {
    if (kIsWeb) {
      throw const P2PException(P2PErrorCode.unsupported,
          'Browsers route playback per renderer: use RTCVideoRenderer.audioOutput(deviceId)');
    }
    return Helper.selectAudioOutput(deviceId);
  }

  /// Switches between loudspeaker and earpiece on Android and iOS.
  @override
  Future<void> setSpeakerphone(bool enabled) {
    if (kIsWeb) {
      throw const P2PException(P2PErrorCode.unsupported,
          'Speakerphone routing is not available in browsers');
    }
    return Helper.setSpeakerphoneOn(enabled);
  }

  /// Switches camera: flips front/rear on mobile, cycles devices elsewhere.
  /// Returns the new track when the capture device was replaced, else null.
  @override
  Future<MediaStreamTrack?> switchCamera() async {
    final track = _video;
    if (track == null) {
      throw const P2PException(
          P2PErrorCode.mediaFailure, 'The camera is not running');
    }
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      await Helper.switchCamera(track);
      return null;
    }
    final cameras = (await devices())
        .where((MediaDeviceInfo d) => d.kind == 'videoinput')
        .toList();
    if (cameras.length < 2) {
      throw const P2PException(
          P2PErrorCode.unsupported, 'Only one camera is available');
    }
    final currentId = _videoConfig.deviceId ?? track.getSettings()['deviceId'];
    final index =
        cameras.indexWhere((MediaDeviceInfo d) => d.deviceId == currentId);
    final next = cameras[(index + 1) % cameras.length];
    return replaceVideo(VideoConfig(
      width: _videoConfig.width,
      height: _videoConfig.height,
      frameRate: _videoConfig.frameRate,
      facing: _videoConfig.facing,
      maxBitrateKbps: _videoConfig.maxBitrateKbps,
      deviceId: next.deviceId,
    ));
  }

  Future<MediaStreamTrack> _captureTrack(Map<String, dynamic> constraints,
      {required bool audio}) async {
    final captured = await _capture(constraints);
    final tracks = audio ? captured.getAudioTracks() : captured.getVideoTracks();
    if (tracks.isEmpty) {
      await captured.dispose();
      throw P2PException(P2PErrorCode.mediaFailure,
          audio ? 'No microphone track was produced' : 'No camera track was produced');
    }
    final track = tracks.first;
    final id = track.id;
    if (id != null) _captured[id] = captured;
    return track;
  }

  Future<MediaStream> _capture(Map<String, dynamic> constraints) async {
    try {
      return await navigator.mediaDevices.getUserMedia(constraints);
    } catch (error) {
      final text = error.toString().toLowerCase();
      final denied = text.contains('permission') ||
          text.contains('notallowed') ||
          text.contains('denied');
      final what = constraints['video'] == false ? 'microphone' : 'camera';
      throw P2PException(
        denied ? P2PErrorCode.permissionDenied : P2PErrorCode.mediaFailure,
        denied
            ? 'Access to the $what was denied'
            : 'Could not start the $what',
        cause: error,
      );
    }
  }

  Future<void> _release(MediaStreamTrack track) async {
    track.onEnded = null;
    try {
      await _stream?.removeTrack(track);
    } catch (_) {}
    try {
      await track.stop();
    } catch (_) {}
    final id = track.id;
    final wrapper = id == null ? null : _captured.remove(id);
    try {
      await wrapper?.dispose();
    } catch (_) {}
  }

  void _reportFailure(String message) {
    if (!_failures.isClosed) {
      _failures.add(P2PException(P2PErrorCode.mediaFailure, message));
    }
  }

  /// Stops all tracks and releases the stream.
  @override
  Future<void> dispose() async {
    for (final capture in List<MediaScreenCapture>.of(_screens)) {
      await stopScreenCapture(capture);
    }
    final audio = _audio;
    final video = _video;
    _audio = null;
    _video = null;
    if (audio != null) await _release(audio);
    if (video != null) await _release(video);
    try {
      await _stream?.dispose();
    } catch (_) {}
    _stream = null;
    if (_deviceChangeHookInstalled) {
      try {
        navigator.mediaDevices.ondevicechange = null;
      } catch (_) {}
      _deviceChangeHookInstalled = false;
    }
    await _deviceChanges?.close();
    _deviceChanges = null;
    await _failures.close();
  }
}
