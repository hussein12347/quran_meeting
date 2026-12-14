import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:quran_meeting/meeting/meeting_controller.dart';

/// The camera settings a meeting uses when the camera is turned on inside the
/// call, with or without a device already chosen.
///
/// The bug this covers: choosing a camera passed `VideoConfig(deviceId: ...)`,
/// which falls back to the constructor defaults (24 fps, no bitrate cap) and
/// silently replaced the meeting's configured 20 fps / 450 kbps.
void main() {
  const configured = VideoConfig(
    width: 640,
    height: 480,
    frameRate: 20,
    maxBitrateKbps: 450,
  );

  test('no chosen device keeps the meeting configuration untouched', () {
    expect(cameraConfigFor(configured, null), isNull,
        reason: 'a null config means "use what the room already has"');
  });

  test('a chosen device keeps frame rate, size and bitrate cap', () {
    final config = cameraConfigFor(configured, 'camera-2')!;
    expect(config.deviceId, 'camera-2');
    expect(config.frameRate, 20,
        reason: 'the meeting frame rate must survive a device change');
    expect(config.maxBitrateKbps, 450,
        reason: 'the bitrate cap must survive a device change');
    expect(config.width, 640);
    expect(config.height, 480);
  });

  test('a device change on a default room still produces a valid config', () {
    final config = cameraConfigFor(const VideoConfig(), 'camera-1')!;
    expect(() => config.validate(), returnsNormally);
    expect(config.deviceId, 'camera-1');
  });
}
