import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart'
    show MediaDeviceInfo, MediaStream, MediaStreamTrack;
import 'package:p2p_rooms/p2p_rooms.dart';

/// A media stream that exists only in memory.
///
/// Real WebRTC hands every receiver its own [MediaStream] object with the same
/// id and the tracks the sender published, so [mirror] builds exactly that:
/// a different object, same id, same tracks.
final class FakeStream extends MediaStream {
  FakeStream(String id) : super(id, 'fake');

  final List<MediaStreamTrack> _tracks = <MediaStreamTrack>[];

  @override
  bool? get active => true;

  @override
  Future<void> getMediaTracks() async {}

  @override
  Future<void> addTrack(MediaStreamTrack track, {bool addToNative = true}) async {
    if (!_tracks.contains(track)) _tracks.add(track);
  }

  @override
  Future<void> removeTrack(MediaStreamTrack track,
      {bool removeFromNative = true}) async {
    _tracks.remove(track);
  }

  @override
  List<MediaStreamTrack> getTracks() => List<MediaStreamTrack>.of(_tracks);

  @override
  List<MediaStreamTrack> getAudioTracks() =>
      _tracks.where((MediaStreamTrack t) => t.kind == 'audio').toList();

  @override
  List<MediaStreamTrack> getVideoTracks() =>
      _tracks.where((MediaStreamTrack t) => t.kind == 'video').toList();

  /// The object a receiving peer would be handed: same id, same tracks.
  FakeStream mirror() {
    final copy = FakeStream(id);
    for (final track in _tracks) {
      copy._tracks.add(track);
    }
    return copy;
  }

  @override
  String toString() => 'FakeStream($id, ${_tracks.length} tracks)';
}

/// A media track that exists only in memory.
final class FakeTrack extends MediaStreamTrack {
  FakeTrack(this.kind, this.id);

  @override
  final String? kind;

  @override
  final String? id;

  bool _enabled = true;
  bool _stopped = false;

  @override
  bool get enabled => _enabled;

  @override
  set enabled(bool value) => _enabled = value;

  @override
  String? get label => 'fake-$kind';

  @override
  bool? get muted => false;

  /// Whether [stop] was called.
  bool get stopped => _stopped;

  @override
  Future<void> stop() async {
    _stopped = true;
  }

  @override
  Future<void> dispose() async {}

  @override
  String toString() => 'FakeTrack($kind, $id, enabled=$_enabled)';
}

/// A screen capture that exists only in memory.
final class FakeScreenCapture implements MediaCapture {
  FakeScreenCapture(this.stream, this.video, this.audio, this.streamId);

  @override
  final FakeStream stream;

  @override
  final FakeTrack video;

  @override
  final FakeTrack? audio;

  @override
  final String streamId;

  final Completer<void> _ended = Completer<void>();

  bool _stopped = false;

  /// Whether the capture was released.
  bool get stopped => _stopped;

  void markStopped() => _stopped = true;

  @override
  bool get hasAudio => audio != null;

  @override
  int? get width => 1920;

  @override
  int? get height => 1080;

  @override
  Future<void> get ended => _ended.future;

  /// Simulates the operating system ending the capture (OS dialog, browser
  /// bar, revoked permission).
  void endBySystem() {
    if (!_ended.isCompleted) _ended.complete();
  }
}

/// A capture layer that needs no camera, microphone or screen.
///
/// It behaves like the real [MediaController] where the room can observe it:
/// one local stream holding the microphone and camera tracks, tracks that are
/// added and removed from that stream, and screen captures with their own
/// stream. [startVideo] can be made to fail to exercise capture errors.
final class FakeMediaBackend implements MediaBackend {
  FakeMediaBackend(this.label, {VideoConfig video = const VideoConfig()})
      : _videoConfig = video;

  /// Name used in stream and track ids, so a test can tell senders apart.
  final String label;

  final FakeStream _stream = FakeStream('local-stream');

  FakeTrack? _audio;
  FakeTrack? _video;
  bool _audioMuted = false;
  VideoConfig _videoConfig;
  int _sequence = 0;

  final StreamController<P2PException> _failures =
      StreamController<P2PException>.broadcast();
  final StreamController<void> _deviceChanges =
      StreamController<void>.broadcast();

  /// Number of times each capture call ran.
  int startVideoCalls = 0;
  int stopVideoCalls = 0;
  int startAudioCalls = 0;
  int stopAudioCalls = 0;
  int screenStarts = 0;
  int screenStops = 0;

  /// When set, [startVideo] throws it (a camera that will not open).
  P2PException? videoError;

  /// When set, [startAudio] throws it.
  P2PException? audioError;

  /// When set, [startScreenCapture] throws it.
  P2PException? screenError;

  /// Screen captures created so far.
  final List<FakeScreenCapture> captures = <FakeScreenCapture>[];

  @override
  MediaStream? get stream => _stream;

  @override
  bool get audioEnabled => _audio != null;

  @override
  bool get audioMuted => _audioMuted;

  @override
  bool get videoEnabled => _video != null;

  @override
  MediaStreamTrack? get audioTrack => _audio;

  @override
  MediaStreamTrack? get videoTrack => _video;

  @override
  VideoConfig get videoConfig => _videoConfig;

  @override
  Stream<P2PException> get failures => _failures.stream;

  @override
  Stream<void> get deviceChanges => _deviceChanges.stream;

  /// Reports a capture failure the way the real controller does.
  void reportFailure(P2PException error) => _failures.add(error);

  /// Simulates a device being plugged in or removed.
  void reportDeviceChange() => _deviceChanges.add(null);

  @override
  Future<MediaStreamTrack> startAudio({String? deviceId}) async {
    startAudioCalls++;
    final error = audioError;
    if (error != null) throw error;
    final existing = _audio;
    if (existing != null) return existing;
    final track = FakeTrack('audio', 'mic-$label-${_sequence++}');
    await _stream.addTrack(track);
    track.enabled = !_audioMuted;
    _audio = track;
    return track;
  }

  @override
  Future<MediaStreamTrack?> stopAudio() async {
    stopAudioCalls++;
    final track = _audio;
    if (track == null) return null;
    _audio = null;
    await _stream.removeTrack(track);
    await track.stop();
    return track;
  }

  @override
  void setAudioMuted(bool muted) {
    _audioMuted = muted;
    _audio?.enabled = !muted;
  }

  @override
  Future<MediaStreamTrack> startVideo({VideoConfig? config}) async {
    startVideoCalls++;
    final error = videoError;
    if (error != null) throw error;
    final existing = _video;
    if (existing != null) return existing;
    if (config != null) _videoConfig = config;
    final track = FakeTrack('video', 'cam-$label-${_sequence++}');
    await _stream.addTrack(track);
    _video = track;
    return track;
  }

  @override
  Future<MediaStreamTrack?> stopVideo() async {
    stopVideoCalls++;
    final track = _video;
    if (track == null) return null;
    _video = null;
    await _stream.removeTrack(track);
    await track.stop();
    return track;
  }

  @override
  Future<MediaStreamTrack> replaceVideo(VideoConfig config) async {
    _videoConfig = config;
    final previous = _video;
    final track = FakeTrack('video', 'cam-$label-${_sequence++}');
    await _stream.addTrack(track);
    _video = track;
    if (previous != null) {
      await _stream.removeTrack(previous);
      await previous.stop();
    }
    return track;
  }

  @override
  Future<MediaStreamTrack?> selectAudioInput(String deviceId) async {
    _audioConfigDevice = deviceId;
    return null;
  }

  String? _audioConfigDevice;

  /// Last audio input requested through [selectAudioInput].
  String? get selectedAudioInput => _audioConfigDevice;

  @override
  Future<void> selectAudioOutput(String deviceId) async {}

  @override
  Future<void> setSpeakerphone(bool enabled) async {}

  @override
  Future<MediaStreamTrack?> switchCamera() async {
    if (_video == null) {
      throw const P2PException(
          P2PErrorCode.mediaFailure, 'The camera is not running');
    }
    return replaceVideo(_videoConfig);
  }

  @override
  Future<List<MediaDeviceInfo>> devices() async =>
      <MediaDeviceInfo>[
        MediaDeviceInfo(
            deviceId: 'mic-$label', label: 'Microphone', kind: 'audioinput')
      ];

  @override
  Future<MediaCapture> startScreenCapture(ScreenCaptureOptions options) async {
    screenStarts++;
    final error = screenError;
    if (error != null) throw error;
    final streamId = 'screen-$label-${captures.length}';
    final stream = FakeStream(streamId);
    final video = FakeTrack('video', '$streamId-video');
    await stream.addTrack(video);
    final capture = FakeScreenCapture(stream, video, null, streamId);
    captures.add(capture);
    return capture;
  }

  @override
  Future<void> stopScreenCapture(MediaCapture capture) async {
    screenStops++;
    if (capture is FakeScreenCapture) {
      capture.markStopped();
      await capture.video.stop();
    }
  }

  @override
  Future<void> dispose() async {
    _audio = null;
    _video = null;
    await _failures.close();
    await _deviceChanges.close();
  }
}
