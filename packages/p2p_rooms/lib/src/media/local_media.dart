import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Immutable capture & audio constraints for [LocalMedia].
final class LocalMediaConfig {
  /// Creates a [LocalMediaConfig].
  const LocalMediaConfig({
    this.hd1to1Width = 1280,
    this.hd1to1Height = 720,
    this.hd1to1Fps = 30,
    this.multiPartyWidth = 640,
    this.multiPartyHeight = 360,
    this.multiPartyFps = 24,
    this.echoCancellation = true,
    this.noiseSuppression = true,
    this.autoGainControl = true,
  });

  final int hd1to1Width;
  final int hd1to1Height;
  final int hd1to1Fps;
  final int multiPartyWidth;
  final int multiPartyHeight;
  final int multiPartyFps;
  final bool echoCancellation;
  final bool noiseSuppression;
  final bool autoGainControl;

  /// Builds `getUserMedia` constraints based on participant count & network.
  Map<String, dynamic> toConstraints({
    required bool audio,
    required bool video,
    required bool isMultiPartyOrCellular,
  }) {
    final width = isMultiPartyOrCellular ? multiPartyWidth : hd1to1Width;
    final height = isMultiPartyOrCellular ? multiPartyHeight : hd1to1Height;
    final fps = isMultiPartyOrCellular ? multiPartyFps : hd1to1Fps;
    return <String, dynamic>{
      'audio': audio
          ? <String, dynamic>{
              'echoCancellation': echoCancellation,
              'noiseSuppression': noiseSuppression,
              'autoGainControl': autoGainControl,
              'channelCount': 1,
              'sampleRate': 48000,
            }
          : false,
      'video': video
          ? <String, dynamic>{
              'facingMode': 'user',
              'width': <String, dynamic>{'ideal': width},
              'height': <String, dynamic>{'ideal': height},
              'frameRate': <String, dynamic>{'ideal': fps},
            }
          : false,
    };
  }
}

/// Abstract local media capture service owned by [MeetingRoom].
abstract interface class LocalMedia {
  MediaStream? get stream;
  MediaStreamTrack? get audioTrack;
  MediaStreamTrack? get videoTrack;
  bool get isAudioMuted;
  bool get isVideoMuted;

  /// Acquires local audio/video tracks (never called in `build` or constructors).
  Future<void> start({
    required bool audio,
    required bool video,
    bool isMultiPartyOrCellular = false,
  });

  /// Track-level audio mute (`track.enabled = !muted`), zero renegotiation.
  Future<void> setAudioMuted(bool muted);

  /// Track-level video mute (`track.enabled = !muted`), zero renegotiation.
  Future<void> setVideoMuted(bool muted);

  /// Switches front/rear camera without renegotiation.
  Future<void> switchCamera();

  /// Adapts capture resolution/fps when participant count crosses 3+ or on cellular.
  Future<void> adaptCapture({required bool isMultiPartyOrCellular});

  /// Stops and disposes owned local tracks and stream.
  Future<void> dispose();
}

/// Default `flutter_webrtc` implementation of [LocalMedia].
final class WebRtcLocalMedia implements LocalMedia {
  WebRtcLocalMedia({this.config = const LocalMediaConfig()});

  final LocalMediaConfig config;

  MediaStream? _stream;
  MediaStreamTrack? _audio;
  MediaStreamTrack? _video;
  bool _audioMuted = false;
  bool _videoMuted = false;
  bool _isMultiPartyOrCellular = false;

  @override
  MediaStream? get stream => _stream;

  @override
  MediaStreamTrack? get audioTrack => _audio;

  @override
  MediaStreamTrack? get videoTrack => _video;

  @override
  bool get isAudioMuted => _audioMuted;

  @override
  bool get isVideoMuted => _videoMuted;

  @override
  Future<void> start({
    required bool audio,
    required bool video,
    bool isMultiPartyOrCellular = false,
  }) async {
    _isMultiPartyOrCellular = isMultiPartyOrCellular;
    if (!audio && !video) return;
    final captured = await navigator.mediaDevices.getUserMedia(
      config.toConstraints(
        audio: audio,
        video: video,
        isMultiPartyOrCellular: isMultiPartyOrCellular,
      ),
    );
    _stream = captured;
    final audioTracks = captured.getAudioTracks();
    final videoTracks = captured.getVideoTracks();
    _audio = audioTracks.isNotEmpty ? audioTracks.first : null;
    _video = videoTracks.isNotEmpty ? videoTracks.first : null;
    if (_audio != null) _audio!.enabled = !_audioMuted;
    if (_video != null) _video!.enabled = !_videoMuted;
  }

  @override
  Future<void> setAudioMuted(bool muted) async {
    _audioMuted = muted;
    if (_audio != null) _audio!.enabled = !muted;
  }

  @override
  Future<void> setVideoMuted(bool muted) async {
    _videoMuted = muted;
    if (_video != null) _video!.enabled = !muted;
  }

  @override
  Future<void> switchCamera() async {
    final track = _video;
    if (track == null) return;
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      await Helper.switchCamera(track);
    }
  }

  @override
  Future<void> adaptCapture({required bool isMultiPartyOrCellular}) async {
    if (_isMultiPartyOrCellular == isMultiPartyOrCellular) return;
    _isMultiPartyOrCellular = isMultiPartyOrCellular;
    final track = _video;
    if (track == null) return;
    final width =
        isMultiPartyOrCellular ? config.multiPartyWidth : config.hd1to1Width;
    final height =
        isMultiPartyOrCellular ? config.multiPartyHeight : config.hd1to1Height;
    final fps =
        isMultiPartyOrCellular ? config.multiPartyFps : config.hd1to1Fps;
    try {
      await track.applyConstraints(<String, dynamic>{
        'width': <String, dynamic>{'ideal': width},
        'height': <String, dynamic>{'ideal': height},
        'frameRate': <String, dynamic>{'ideal': fps},
      });
    } catch (_) {
      // Some devices disallow live applyConstraints; sender limits still cap bandwidth.
    }
  }

  @override
  Future<void> dispose() async {
    final a = _audio;
    final v = _video;
    final s = _stream;
    _audio = null;
    _video = null;
    _stream = null;
    for (final track in <MediaStreamTrack?>[a, v]) {
      if (track == null) continue;
      try {
        await track.stop();
      } catch (_) {}
    }
    if (s != null) {
      try {
        await s.dispose();
      } catch (_) {}
    }
  }
}

