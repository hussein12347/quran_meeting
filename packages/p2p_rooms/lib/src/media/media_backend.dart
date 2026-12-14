import 'package:flutter_webrtc/flutter_webrtc.dart'
    show MediaDeviceInfo, MediaStream, MediaStreamTrack;

import '../config/media_config.dart';
import '../errors/p2p_exception.dart';
import '../services/screen_share_service.dart';
import '../services/share_models.dart';

/// A screen capture that exposes its media, so the room can publish it.
///
/// [ScreenCapture] alone is enough for a custom [ScreenShareBackend]; the
/// built-in backend needs the stream and tracks to attach them to every peer
/// connection, which is what this interface adds.
abstract interface class MediaCapture implements ScreenCapture {
  /// Stream holding the capture tracks.
  MediaStream get stream;

  /// Screen video track.
  MediaStreamTrack get video;

  /// System or tab audio, when captured.
  MediaStreamTrack? get audio;
}

/// The capture side of a room: microphone, camera, screen and devices.
///
/// [MediaController] is the real implementation. The interface exists so a
/// room can be built with a substitute capture layer, which is what lets the
/// media state machine run in tests without a camera, a microphone or a
/// screen. Everything above this interface (rooms, peers, protocol) is the
/// real code in both cases.
abstract interface class MediaBackend {
  /// Stream holding the local tracks; attach it to a renderer for preview.
  MediaStream? get stream;

  /// Whether a microphone track exists.
  bool get audioEnabled;

  /// Whether the microphone track is muted.
  bool get audioMuted;

  /// Whether a camera track exists.
  bool get videoEnabled;

  /// Current microphone track.
  MediaStreamTrack? get audioTrack;

  /// Current camera track.
  MediaStreamTrack? get videoTrack;

  /// Current video preferences.
  VideoConfig get videoConfig;

  /// Track failures (device unplugged, capture stopped by the OS).
  Stream<P2PException> get failures;

  /// Fires when the set of media devices changes.
  Stream<void> get deviceChanges;

  /// Starts capturing audio.
  Future<MediaStreamTrack> startAudio({String? deviceId});

  /// Stops capturing audio and releases the microphone.
  Future<MediaStreamTrack?> stopAudio();

  /// Mutes or unmutes the microphone without renegotiation.
  void setAudioMuted(bool muted);

  /// Starts capturing video.
  Future<MediaStreamTrack> startVideo({VideoConfig? config});

  /// Stops capturing video and releases the camera.
  Future<MediaStreamTrack?> stopVideo();

  /// Captures a new video track, releasing the previous one.
  Future<MediaStreamTrack> replaceVideo(VideoConfig config);

  /// Routes capture to [deviceId]; returns a new track when the platform
  /// replaces it instead of switching in place.
  Future<MediaStreamTrack?> selectAudioInput(String deviceId);

  /// Routes playback to [deviceId].
  Future<void> selectAudioOutput(String deviceId);

  /// Switches between loudspeaker and earpiece.
  Future<void> setSpeakerphone(bool enabled);

  /// Switches camera; returns the new track when the device was replaced.
  Future<MediaStreamTrack?> switchCamera();

  /// Lists capture and playback devices.
  Future<List<MediaDeviceInfo>> devices();

  /// Starts capturing the screen (or a window, or a browser tab).
  Future<MediaCapture> startScreenCapture(ScreenCaptureOptions options);

  /// Stops and releases a capture.
  Future<void> stopScreenCapture(MediaCapture capture);

  /// Stops all tracks and releases the stream.
  Future<void> dispose();
}
