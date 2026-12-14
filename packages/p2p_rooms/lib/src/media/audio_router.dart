import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Active audio output route during a meeting.
enum AudioOutputRoute {
  earpiece,
  speaker,
  wiredHeadset,
  bluetooth,
}

/// Platform seam for configuring audio session (`voiceCommunication`) and
/// switching hardware audio routes.
abstract interface class AudioRoutePlatform {
  /// Configures the OS audio session before capture (e.g. `voiceCommunication` on iOS).
  Future<void> configureVoiceSession();

  /// Switches speakerphone on (`true`) or earpiece (`false`).
  Future<void> setSpeakerphoneOn(bool enabled);

  /// Routes audio output to a specific device ID (e.g. Bluetooth / wired headset).
  Future<void> selectAudioOutput(String deviceId);

  /// Lists available audio output devices.
  Future<List<MediaDeviceInfo>> listAudioOutputs();
}

/// Default `flutter_webrtc` implementation of [AudioRoutePlatform].
final class WebRtcAudioRoutePlatform implements AudioRoutePlatform {
  const WebRtcAudioRoutePlatform();

  @override
  Future<void> configureVoiceSession() async {
    if (kIsWeb) return;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await Helper.setAppleAudioConfiguration(
        AppleAudioConfiguration(
          appleAudioCategory: AppleAudioCategory.playAndRecord,
          appleAudioCategoryOptions: <AppleAudioCategoryOption>{
            AppleAudioCategoryOption.allowBluetooth,
            AppleAudioCategoryOption.allowBluetoothA2DP,
            AppleAudioCategoryOption.defaultToSpeaker,
          },
          appleAudioMode: AppleAudioMode.voiceChat,
        ),
      );
    }
  }

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {
    if (kIsWeb) return;
    await Helper.setSpeakerphoneOn(enabled);
  }

  @override
  Future<void> selectAudioOutput(String deviceId) async {
    if (kIsWeb) return;
    await Helper.selectAudioOutput(deviceId);
  }

  @override
  Future<List<MediaDeviceInfo>> listAudioOutputs() async {
    final devices = await navigator.mediaDevices.enumerateDevices();
    return devices
        .where((d) => d.kind == 'audiooutput')
        .toList(growable: false);
  }
}

/// Manages audio routing across speaker, earpiece, wired headset, and Bluetooth.
///
/// A Bluetooth headset connecting mid-call automatically promotes audio to
/// Bluetooth so calls never stay stuck on the earpiece.
final class AudioRouter {
  AudioRouter({
    AudioRoutePlatform? platform,
    this.preferSpeakerByDefault = true,
  }) : _platform = platform ?? const WebRtcAudioRoutePlatform();

  final AudioRoutePlatform _platform;
  final bool preferSpeakerByDefault;

  final StreamController<AudioOutputRoute> _routes =
      StreamController<AudioOutputRoute>.broadcast();

  AudioOutputRoute _currentRoute = AudioOutputRoute.earpiece;
  bool _userPrefersSpeaker = true;
  bool _hasWiredHeadset = false;
  bool _hasBluetooth = false;
  String? _bluetoothDeviceId;
  String? _wiredDeviceId;

  /// Stream of active [AudioOutputRoute] changes.
  Stream<AudioOutputRoute> get routeChanges => _routes.stream;

  /// Current active audio output route.
  AudioOutputRoute get currentRoute => _currentRoute;

  /// Initializes voice session (`voiceCommunication` / `playAndRecord` + `voiceChat`)
  /// and applies initial route.
  Future<void> initialize() async {
    _userPrefersSpeaker = preferSpeakerByDefault;
    await _platform.configureVoiceSession();
    await refreshDevices();
  }

  /// Re-evaluates connected audio output devices (Bluetooth, wired, speaker/earpiece).
  Future<void> refreshDevices() async {
    final outputs = await _platform.listAudioOutputs();
    String? btId;
    String? wiredId;
    for (final dev in outputs) {
      final label = dev.label.toLowerCase();
      if (label.contains('bluetooth') ||
          label.contains('airpods') ||
          label.contains('buds') ||
          label.contains('headset bt')) {
        btId ??= dev.deviceId;
      } else if (label.contains('wired') ||
          label.contains('headphone') ||
          label.contains('headset')) {
        wiredId ??= dev.deviceId;
      }
    }
    await onHardwareRoutesChanged(
      bluetoothDeviceId: btId,
      wiredDeviceId: wiredId,
    );
  }

  /// Handles mid-call hardware connect/disconnect events.
  Future<void> onHardwareRoutesChanged({
    String? bluetoothDeviceId,
    String? wiredDeviceId,
  }) async {
    _hasBluetooth = bluetoothDeviceId != null;
    _bluetoothDeviceId = bluetoothDeviceId;
    _hasWiredHeadset = wiredDeviceId != null;
    _wiredDeviceId = wiredDeviceId;

    if (_hasBluetooth) {
      await _applyRoute(AudioOutputRoute.bluetooth, deviceId: _bluetoothDeviceId);
    } else if (_hasWiredHeadset) {
      await _applyRoute(AudioOutputRoute.wiredHeadset, deviceId: _wiredDeviceId);
    } else {
      await _applyRoute(
        _userPrefersSpeaker
            ? AudioOutputRoute.speaker
            : AudioOutputRoute.earpiece,
      );
    }
  }

  /// Toggles speakerphone vs earpiece when no external headset overrides it.
  Future<void> setSpeakerphone(bool enabled) async {
    _userPrefersSpeaker = enabled;
    if (_hasBluetooth || _hasWiredHeadset) return;
    await _applyRoute(
      enabled ? AudioOutputRoute.speaker : AudioOutputRoute.earpiece,
    );
  }

  Future<void> _applyRoute(AudioOutputRoute next, {String? deviceId}) async {
    switch (next) {
      case AudioOutputRoute.bluetooth:
      case AudioOutputRoute.wiredHeadset:
        await _platform.setSpeakerphoneOn(false);
        if (deviceId != null && deviceId.isNotEmpty) {
          await _platform.selectAudioOutput(deviceId);
        }
      case AudioOutputRoute.speaker:
        await _platform.setSpeakerphoneOn(true);
      case AudioOutputRoute.earpiece:
        await _platform.setSpeakerphoneOn(false);
    }
    if (_currentRoute != next) {
      _currentRoute = next;
      if (!_routes.isClosed) {
        _routes.add(next);
      }
    }
  }

  /// Releases stream resources.
  Future<void> dispose() async {
    await _routes.close();
  }
}
