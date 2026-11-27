import '../errors/p2p_exception.dart';

/// Camera selection hint for mobile devices.
enum CameraFacing {
  /// Front (selfie) camera.
  user,

  /// Rear camera.
  environment,
}

/// Capture and encoding preferences for video.
final class VideoConfig {
  /// Creates a configuration.
  const VideoConfig({
    this.width = 640,
    this.height = 480,
    this.frameRate = 24,
    this.facing = CameraFacing.user,
    this.maxBitrateKbps,
    this.deviceId,
  });

  /// Capture width in pixels.
  final int width;

  /// Capture height in pixels.
  final int height;

  /// Capture frames per second.
  final int frameRate;

  /// Preferred camera on devices with several.
  final CameraFacing facing;

  /// Upper bound for the encoder bitrate, if any.
  final int? maxBitrateKbps;

  /// Specific capture device.
  final String? deviceId;

  /// Returns a modified copy.
  VideoConfig copyWith({
    int? width,
    int? height,
    int? frameRate,
    CameraFacing? facing,
    int? maxBitrateKbps,
    String? deviceId,
  }) =>
      VideoConfig(
        width: width ?? this.width,
        height: height ?? this.height,
        frameRate: frameRate ?? this.frameRate,
        facing: facing ?? this.facing,
        maxBitrateKbps: maxBitrateKbps ?? this.maxBitrateKbps,
        deviceId: deviceId ?? this.deviceId,
      );

  /// Constraint map for `getUserMedia`.
  ///
  /// Plain numbers are the one form read identically by the Android, Darwin
  /// and desktop plugins and by browsers (where a number means "ideal"), so no
  /// platform-specific `mandatory` block is needed.
  Map<String, dynamic> toConstraints() => <String, dynamic>{
        'width': width,
        'height': height,
        'frameRate': frameRate,
        'facingMode': facing == CameraFacing.user ? 'user' : 'environment',
        if (deviceId != null) 'deviceId': deviceId,
      };

  /// Throws [P2PException] when a value is out of range.
  void validate() {
    if (width < 16 || width > 7680 || height < 16 || height > 4320) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'Unsupported video resolution');
    }
    if (frameRate < 1 || frameRate > 120) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'frameRate must be 1..120');
    }
    if (maxBitrateKbps != null && maxBitrateKbps! < 30) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'maxBitrateKbps must be >= 30');
    }
  }
}

/// Capture preferences for audio.
final class AudioConfig {
  /// Creates a configuration.
  const AudioConfig({
    this.echoCancellation = true,
    this.noiseSuppression = true,
    this.autoGainControl = true,
    this.deviceId,
  });

  /// Enables acoustic echo cancellation.
  final bool echoCancellation;

  /// Enables noise suppression.
  final bool noiseSuppression;

  /// Enables automatic gain control.
  final bool autoGainControl;

  /// Specific capture device.
  final String? deviceId;

  /// Copy with a different capture device.
  AudioConfig withDevice(String? deviceId) => AudioConfig(
        echoCancellation: echoCancellation,
        noiseSuppression: noiseSuppression,
        autoGainControl: autoGainControl,
        deviceId: deviceId,
      );

  /// Constraint value for `getUserMedia`.
  Map<String, dynamic> toConstraints() => <String, dynamic>{
        'echoCancellation': echoCancellation,
        'noiseSuppression': noiseSuppression,
        'autoGainControl': autoGainControl,
        if (deviceId != null) 'deviceId': deviceId,
      };
}

/// Media preferences of a room.
final class MediaConfig {
  /// Creates a configuration.
  const MediaConfig({
    this.audio = const AudioConfig(),
    this.video = const VideoConfig(),
    this.receiveAudio = true,
    this.receiveVideo = true,
  });

  /// Audio capture preferences.
  final AudioConfig audio;

  /// Video capture and encoding preferences.
  final VideoConfig video;

  /// Whether offers announce willingness to receive audio.
  final bool receiveAudio;

  /// Whether offers announce willingness to receive video.
  final bool receiveVideo;
}
