import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// What a participant can show, in the order both sides agree on. Everyone
/// sends to three others at once, so the limits are for a phone's upload.
enum MaglisPicture {
  /// Smooth lips matter more than sharpness when watching Tajweed.
  camera(
    maxBitrate: 350000,
    maxFramerate: 20,
    keeps: RTCDegradationPreference.MAINTAIN_FRAMERATE,
  ),

  /// A page of text must stay readable.
  screen(
    maxBitrate: 700000,
    maxFramerate: 10,
    keeps: RTCDegradationPreference.MAINTAIN_RESOLUTION,
  );

  const MaglisPicture({
    required this.maxBitrate,
    required this.maxFramerate,
    required this.keeps,
  });

  final int maxBitrate;
  final int maxFramerate;

  /// What a weak connection or a slow phone gives up last.
  final RTCDegradationPreference keeps;

  /// What is sent of it to somebody who shows it at [size]. A page of text has
  /// no small version: nobody could read it. [isRelayed]: a TURN server carries
  /// it, where every byte is paid for or taken from a small allowance.
  MaglisPictureLimits limitsAt(
    MaglisPictureSize size, {
    bool isRelayed = false,
  }) => switch ((this, size == MaglisPictureSize.small, isRelayed)) {
    (camera, false, true) => (
      maxBitrate: 180000,
      maxFramerate: 15,
      shrink: 1.5,
    ),
    (camera, true, false) => (maxBitrate: 100000, maxFramerate: 15, shrink: 2),
    (camera, true, true) => (maxBitrate: 60000, maxFramerate: 10, shrink: 2),
    (screen, _, true) => (maxBitrate: 350000, maxFramerate: 5, shrink: 1),
    _ => (maxBitrate: maxBitrate, maxFramerate: maxFramerate, shrink: 1),
  };
}

typedef MaglisPictureLimits = ({
  int maxBitrate,
  int maxFramerate,
  double shrink,
});

/// How large somebody shows a picture, so nobody sends more than is seen.
enum MaglisPictureSize {
  off,
  small,
  full;

  static MaglisPictureSize larger(MaglisPictureSize a, MaglisPictureSize b) =>
      a.index > b.index ? a : b;
  static MaglisPictureSize smaller(MaglisPictureSize a, MaglisPictureSize b) =>
      a.index < b.index ? a : b;
}

/// The own camera and screen, and the picture of everyone who shows one.
class MaglisVideo {
  static const int _width = 640, _height = 480;
  static const Duration _secondTry = Duration(milliseconds: 800);

  final VoidCallback? onChanged;

  /// It ended without being asked to: the camera was unplugged, or sharing was
  /// stopped from the browser's own bar.
  final void Function(MaglisPicture kind)? onLost;

  MediaStream? _camera;

  /// Whether the camera should be on, also while it is still opening.
  bool _isCameraWanted = false;
  Future<void>? _openingCamera;
  Future<void>? _closingCamera;
  Future<bool>? _flipping;
  bool _isFrontCamera = true;

  /// The person or the browser said no. Asking again would only annoy.
  bool _isRefused = false;

  /// Which of several cameras to use where they have no front and back.
  String? _cameraId;

  MediaStream? _screen;
  Future<bool>? _openingScreen;
  bool _closed = false;

  /// By [_keyOf]; our own are under [_local].
  final Map<String, RTCVideoRenderer> _renderers = {};
  final Set<String> _opening = {};

  /// What each renderer has to show.
  final Map<String, MediaStream> _visible = {};

  /// What the others' connections carry. A camera that is off carries nothing,
  /// which looks like a frozen picture, so only their word in [_on] counts.
  final Map<String, MediaStream> _received = {};
  final Set<String> _on = {};

  MaglisVideo({this.onChanged, this.onLost});

  static const String _local = '';
  static String _keyOf(String peerId, MaglisPicture kind) =>
      '${kind.name}:$peerId';

  static bool get _isPhone =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  bool get isVideoOn => _isCameraWanted && _camera != null;
  bool get isCameraWanted => _isCameraWanted;
  bool get isFrontCamera => _isFrontCamera;
  bool get isScreenSharing => _screen != null;

  /// Not on phones: Android ends an app that captures the screen without a
  /// foreground service of its own, iOS needs a broadcast extension, and phone
  /// browsers cannot do it at all.
  bool get isScreenShareSupported => !_isPhone;

  MediaStream? streamOf(MaglisPicture kind) => switch (kind) {
    MaglisPicture.camera => isVideoOn ? _camera : null,
    MaglisPicture.screen => _screen,
  };

  RTCVideoRenderer? get localRenderer =>
      _renderers[_keyOf(_local, MaglisPicture.camera)];
  RTCVideoRenderer? get localScreenRenderer =>
      _renderers[_keyOf(_local, MaglisPicture.screen)];
  RTCVideoRenderer? remoteRenderer(String peerId) =>
      _renderers[_keyOf(peerId, MaglisPicture.camera)];
  RTCVideoRenderer? remoteScreenRenderer(String peerId) =>
      _renderers[_keyOf(peerId, MaglisPicture.screen)];

  // ── Camera ────────────────────────────────────────────────────────────────

  /// Returns null when there is none to use, or it was switched off meanwhile.
  Future<MediaStream?> openCamera() async {
    if (_closed) return null;
    _isCameraWanted = true;
    if (_camera == null) await (_openingCamera ??= _openCamera());
    return streamOf(MaglisPicture.camera);
  }

  Future<void> _openCamera() async {
    try {
      // Again if it was switched off and on while the device was answering.
      while (_isCameraWanted && !_closed && _camera == null) {
        await _closingCamera;
        var stream = await _captureCamera();
        // The preview, or another app, may only just have let go of it.
        if (stream == null && !_isRefused && _isCameraWanted && !_closed) {
          await Future<void>.delayed(_secondTry);
          if (_isCameraWanted && !_closed) stream = await _captureCamera();
        }
        if (stream == null) {
          _isCameraWanted = false;
        } else if (!_isCameraWanted || _closed) {
          await _release(stream);
        } else {
          _useCamera(stream);
        }
      }
    } finally {
      _openingCamera = null;
    }
    onChanged?.call();
  }

  void _useCamera(MediaStream stream) {
    _camera = stream;
    // Only browsers tell.
    stream.getVideoTracks().firstOrNull?.onEnded = () {
      if (_camera != stream) return;
      unawaited(closeCamera());
      onLost?.call(MaglisPicture.camera);
    };
    _show(_keyOf(_local, MaglisPicture.camera), stream);
  }

  Future<MediaStream?> _captureCamera() async {
    _isRefused = false;
    final size = {
      'width': {'ideal': _width},
      'height': {'ideal': _height},
      'frameRate': {'ideal': MaglisPicture.camera.maxFramerate},
    };
    for (final video in [
      {
        ...size,
        if (_cameraId case final id?) ...{
          'deviceId': id,
          // The Windows library reads this one instead.
          'optional': [
            {'sourceId': id},
          ],
        } else if (_isPhone)
          'facingMode': _isFrontCamera ? 'user' : 'environment',
      },
      true,
    ]) {
      try {
        final stream = await navigator.mediaDevices.getUserMedia({
          'audio': false,
          'video': video,
        });
        if (stream.getVideoTracks().isNotEmpty) return stream;
        await _release(stream);
      } catch (e) {
        if (kDebugMode) debugPrint('[MaglisVideo] camera: $e');
        _isRefused = '$e'.contains('NotAllowed');
        if (_isRefused) return null;
      }
    }
    return null;
  }

  /// Also turns off the camera's light.
  Future<void> closeCamera() async {
    _isCameraWanted = false;
    final stream = _camera;
    _camera = null;
    if (stream == null) return;
    _show(_keyOf(_local, MaglisPicture.camera), null);
    onChanged?.call();
    await (_closingCamera = _release(stream));
  }

  /// Front or back on a phone, the next one on a computer. Returns whether
  /// another one is in use now.
  Future<bool> flipCamera() =>
      _flipping ??= _flipCamera().whenComplete(() => _flipping = null);

  Future<bool> _flipCamera() async {
    final current = _camera;
    final track = current?.getVideoTracks().firstOrNull;
    if (current == null || track == null || !isVideoOn) return false;
    try {
      if (_isPhone && !kIsWeb) {
        await Helper.switchCamera(track);
        _isFrontCamera = !_isFrontCamera;
        onChanged?.call();
        return true;
      }
      final cameras = [
        for (final device in await navigator.mediaDevices.enumerateDevices())
          if (device.kind == 'videoinput') device.deviceId,
      ];
      if (cameras.length < 2) return false;
      final old = _cameraId ?? track.getSettings()['deviceId'] as String?;
      _cameraId = cameras[(cameras.indexOf(old ?? '') + 1) % cameras.length];
      // Most phones do not open a second camera while the first is in use.
      await _release(current);
      final next = await _captureCamera();
      if (_camera != current) {
        // Switched off meanwhile, or opened anew.
        await _release(next);
        return false;
      }
      if (next == null) {
        await closeCamera();
        onLost?.call(MaglisPicture.camera);
        return false;
      }
      _isFrontCamera = _facingOf(next) != 'environment';
      _useCamera(next);
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('[MaglisVideo] flip: $e');
      return false;
    }
  }

  static Object? _facingOf(MediaStream stream) {
    try {
      return stream.getVideoTracks().firstOrNull?.getSettings()['facingMode'];
    } catch (_) {
      return null; // Not every platform knows.
    }
  }

  // ── Screen ────────────────────────────────────────────────────────────────

  /// Returns whether the screen is shared now.
  Future<bool> startScreenShare() async {
    if (_closed || !isScreenShareSupported) return false;
    return _screen != null || await (_openingScreen ??= _openScreen());
  }

  Future<bool> _openScreen() async {
    try {
      final stream = await _captureScreen();
      if (stream == null || _closed) {
        await _release(stream);
        return false;
      }
      _screen = stream;
      stream.getVideoTracks().firstOrNull?.onEnded = () {
        if (_screen != stream) return;
        unawaited(stopScreenShare());
        onLost?.call(MaglisPicture.screen);
      };
      _show(_keyOf(_local, MaglisPicture.screen), stream);
      onChanged?.call();
      return true;
    } catch (e) {
      // Also when the person closes the browser's window without choosing.
      if (kDebugMode) debugPrint('[MaglisVideo] screen: $e');
      return false;
    } finally {
      _openingScreen = null;
    }
  }

  static Future<MediaStream?> _captureScreen() async {
    final int rate = MaglisPicture.screen.maxFramerate;
    if (kIsWeb) {
      return navigator.mediaDevices.getDisplayMedia({
        'audio': false,
        'video': {
          'width': {'max': 1920},
          'height': {'max': 1080},
          'frameRate': {'max': rate},
        },
      });
    }
    // Computers have no window of their own to choose from, and know no screen
    // before they were asked to list them.
    final screens = await desktopCapturer.getSources(
      types: [SourceType.Screen],
    );
    if (screens.isEmpty) return null;
    return navigator.mediaDevices.getDisplayMedia({
      'audio': false,
      'video': {
        'deviceId': {'exact': screens.first.id},
        'mandatory': {'frameRate': rate.toDouble()},
      },
    });
  }

  Future<void> stopScreenShare() async {
    final stream = _screen;
    if (stream == null) return;
    _screen = null;
    _show(_keyOf(_local, MaglisPicture.screen), null);
    onChanged?.call();
    await _release(stream);
  }

  // ── The others ────────────────────────────────────────────────────────────

  /// What the connection to [peerId] brings, whether or not it is on yet.
  void addRemote(String peerId, MaglisPicture kind, MediaStream stream) {
    final key = _keyOf(peerId, kind);
    _received[key] = stream;
    _refresh(key);
  }

  /// [peerId] says what they show at the moment.
  void setRemoteOn(
    String peerId, {
    required bool camera,
    required bool screen,
  }) {
    for (final (kind, isOn) in [
      (MaglisPicture.camera, camera),
      (MaglisPicture.screen, screen),
    ]) {
      final key = _keyOf(peerId, kind);
      if (isOn ? _on.add(key) : _on.remove(key)) _refresh(key);
    }
  }

  /// Their connection was closed; a new one brings new streams.
  void dropRemote(String peerId) {
    for (final kind in MaglisPicture.values) {
      final key = _keyOf(peerId, kind);
      if (_received.remove(key) != null) _refresh(key);
    }
  }

  void removePeer(String peerId) {
    setRemoteOn(peerId, camera: false, screen: false);
    dropRemote(peerId);
  }

  void _refresh(String key) =>
      _show(key, _on.contains(key) ? _received[key] : null);

  // ── Renderers ─────────────────────────────────────────────────────────────

  void _show(String key, MediaStream? stream) {
    final renderer = _renderers[key];
    if (stream == null || _closed) {
      _visible.remove(key);
      if (_renderers.remove(key) == null) return;
      unawaited(_disposeRenderer(renderer!));
    } else {
      _visible[key] = stream;
      if (renderer == null) {
        if (_opening.add(key)) unawaited(_openRenderer(key));
        return;
      }
      renderer.srcObject = stream;
    }
    onChanged?.call();
  }

  Future<void> _openRenderer(String key) async {
    final renderer = RTCVideoRenderer();
    try {
      await renderer.initialize();
    } catch (e) {
      if (kDebugMode) debugPrint('[MaglisVideo] renderer: $e');
      _opening.remove(key);
      return;
    }
    _opening.remove(key);
    // Whatever is to be shown by now.
    final stream = _visible[key];
    if (stream == null || _closed) return _disposeRenderer(renderer);
    renderer.srcObject = stream;
    _renderers[key] = renderer;
    onChanged?.call();
  }

  static Future<void> _disposeRenderer(RTCVideoRenderer renderer) async {
    try {
      renderer.srcObject = null;
      await renderer.dispose();
    } catch (_) {}
  }

  static Future<void> _release(MediaStream? stream) async {
    if (stream == null) return;
    for (final track in stream.getTracks()) {
      track.onEnded = null;
      try {
        await track.stop();
      } catch (_) {}
    }
    try {
      await stream.dispose();
    } catch (_) {}
  }

  /// Does not wait for a camera that is still opening: it closes by itself.
  Future<void> dispose() async {
    _closed = true;
    _received.clear();
    _on.clear();
    for (final key in List.of(_renderers.keys)) {
      _show(key, null);
    }
    await Future.wait([stopScreenShare(), closeCamera()]);
  }
}
