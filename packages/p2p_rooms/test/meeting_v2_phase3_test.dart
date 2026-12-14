import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:p2p_rooms/meeting.dart';

final class _FakeAudioPlatform implements AudioRoutePlatform {
  final List<String> log = <String>[];
  List<MediaDeviceInfo> outputs = const <MediaDeviceInfo>[];

  @override
  Future<void> configureVoiceSession() async => log.add('configureVoiceSession');

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async =>
      log.add('speaker:$enabled');

  @override
  Future<void> selectAudioOutput(String deviceId) async =>
      log.add('select:$deviceId');

  @override
  Future<List<MediaDeviceInfo>> listAudioOutputs() async => outputs;
}

final class _FakeSignaling implements MeetingSignaling {
  final StreamController<SignalingEnvelope> _envelopes =
      StreamController<SignalingEnvelope>.broadcast(sync: true);
  final StreamController<SignalingConnectionState> _states =
      StreamController<SignalingConnectionState>.broadcast(sync: true);
  SignalingConnectionState _state = SignalingConnectionState.disconnected;

  @override
  Stream<SignalingEnvelope> get envelopes => _envelopes.stream;

  @override
  Stream<SignalingConnectionState> get connectionState => _states.stream;

  @override
  SignalingConnectionState get currentState => _state;

  void setState(SignalingConnectionState next) {
    _state = next;
    _states.add(next);
  }

  void pushIncoming(SignalingEnvelope env) => _envelopes.add(env);

  @override
  Future<void> connect({
    required String roomCode,
    required String localParticipantId,
    required JoinTokenProvider joinToken,
    String? displayName,
  }) async {
    await joinToken(roomCode);
    setState(SignalingConnectionState.connected);
  }

  @override
  Future<void> send(SignalingEnvelope envelope) async {}

  @override
  Future<void> disconnect() async =>
      setState(SignalingConnectionState.disconnected);
}

final class _FakePeerLink implements MeetingPeerLink {
  _FakePeerLink({
    required this.remoteParticipantId,
    required this.isInitiator,
    required this.callbacks,
  });

  @override
  final String remoteParticipantId;

  @override
  final bool isInitiator;

  final MeetingPeerLinkCallbacks callbacks;
  final List<ControlChannelMessage> sentControl = <ControlChannelMessage>[];
  int offerCount = 0;
  PeerLinkStatus _status = PeerLinkStatus.connecting;

  @override
  PeerLinkStatus get status => _status;

  void simulateStatus(PeerLinkStatus next) {
    _status = next;
    callbacks.onStatusChanged(next);
  }

  void simulateIncomingControl(ControlChannelMessage msg) {
    callbacks.onControlMessage(msg);
  }

  @override
  Future<void> start() async {
    if (isInitiator) {
      offerCount++;
      await callbacks.onOffer('offer');
    }
  }

  @override
  Future<void> handleOffer(String sdp, {required int seq}) async {}

  @override
  Future<void> handleAnswer(String sdp, {required int seq}) async {}

  @override
  Future<void> addIceCandidate({
    required String candidate,
    String? sdpMid,
    int? sdpMLineIndex,
  }) async {}

  @override
  Future<void> setLocalTrack(MediaStreamTrack track, MediaStream stream) async {}

  @override
  Future<void> setVideoSendLimits({
    int? maxBitrateKbps,
    int? maxFramerate,
    double? scaleResolutionDownBy,
  }) async {}

  @override
  Future<void> requestNegotiation() async {}

  @override
  Future<void> sendControl(ControlChannelMessage message) async {
    sentControl.add(message);
  }

  @override
  Future<void> restartIce() async {}

  @override
  Future<PeerStatsSnapshot?> sampleStats() async => null;

  @override
  Future<void> close() async => _status = PeerLinkStatus.closed;
}

final class _FakePeerLinkFactory implements MeetingPeerLinkFactory {
  final Map<String, _FakePeerLink> created = <String, _FakePeerLink>{};

  @override
  Future<MeetingPeerLink> create({
    required String localParticipantId,
    required String remoteParticipantId,
    required RtcConfig rtcConfig,
    required MeetingPeerLinkCallbacks callbacks,
  }) async {
    final link = _FakePeerLink(
      remoteParticipantId: remoteParticipantId,
      isInitiator: InitiatorPolicy.isInitiator(
        localParticipantId: localParticipantId,
        remoteParticipantId: remoteParticipantId,
      ),
      callbacks: callbacks,
    );
    created[remoteParticipantId] = link;
    return link;
  }
}

final class _FakeLocalMedia implements LocalMedia {
  final List<String> events = <String>[];
  bool _audioMuted = false;
  bool _videoMuted = false;
  int switchCount = 0;

  @override
  MediaStream? get stream => null;

  @override
  MediaStreamTrack? get audioTrack => null;

  @override
  MediaStreamTrack? get videoTrack => null;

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
    events.add('media.start');
    _audioMuted = !audio;
    _videoMuted = !video;
  }

  @override
  Future<void> setAudioMuted(bool muted) async => _audioMuted = muted;

  @override
  Future<void> setVideoMuted(bool muted) async => _videoMuted = muted;

  @override
  Future<void> switchCamera() async => switchCount++;

  @override
  Future<void> adaptCapture({required bool isMultiPartyOrCellular}) async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  group('Phase 3: audio routing, zero-renego camera switch & mute sync', () {
    test('AudioRouter handles BT connect/disconnect mid-call and speaker toggle', () async {
      final platform = _FakeAudioPlatform();
      final router = AudioRouter(platform: platform, preferSpeakerByDefault: false);

      await router.initialize();
      expect(platform.log.first, 'configureVoiceSession');
      expect(router.currentRoute, AudioOutputRoute.earpiece);

      // Bluetooth headset connects mid-call -> must not stay on earpiece.
      await router.onHardwareRoutesChanged(bluetoothDeviceId: 'bt-1');
      expect(router.currentRoute, AudioOutputRoute.bluetooth);
      expect(platform.log.last, 'select:bt-1');

      // Bluetooth disconnects while wired headset is present -> wired headset.
      await router.onHardwareRoutesChanged(wiredDeviceId: 'wired-1');
      expect(router.currentRoute, AudioOutputRoute.wiredHeadset);
      expect(platform.log.last, 'select:wired-1');

      // All external headsets disconnected -> returns to earpiece, then speaker toggle works.
      await router.onHardwareRoutesChanged();
      expect(router.currentRoute, AudioOutputRoute.earpiece);
      await router.setSpeakerphone(true);
      expect(router.currentRoute, AudioOutputRoute.speaker);

      await router.dispose();
    });

    test('switchCamera triggers 0 SDP offers and mute sync works while signaling offline',
        () async {
      final platform = _FakeAudioPlatform();
      final router = AudioRouter(platform: platform);
      final signaling = _FakeSignaling();
      final peers = _FakePeerLinkFactory();
      final media = _FakeLocalMedia();

      final room = MeetingRoom(
        signaling: signaling,
        peers: peers,
        media: media,
        audioRouter: router,
        config: const MeetingConfig(
          localParticipantId: 'alice',
          displayName: 'Alice',
          joinToken: debugNoOpJoinToken,
        ),
      );

      await room.join(roomCode: 'P3ROOM12345678901234567890');
      expect(platform.log.first, 'configureVoiceSession');

      signaling.pushIncoming(
        const JoinEnvelope(
          room: 'P3ROOM12345678901234567890',
          from: 'bob',
          seq: 1,
          ts: 1000,
          data: <String, dynamic>{'displayName': 'Bob'},
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final bobLink = peers.created['bob']!;
      bobLink.simulateStatus(PeerLinkStatus.connected);
      final offersBeforeSwitch = bobLink.offerCount;

      // Camera switch must not trigger renegotiation.
      await room.switchCamera();
      expect(media.switchCount, 1);
      expect(bobLink.offerCount, offersBeforeSwitch);

      // Signaling goes offline -> mute sync still transmits over meeting-control.
      signaling.setState(SignalingConnectionState.reconnecting);
      await Future<void>.delayed(Duration.zero);
      expect(room.state, MeetingRoomState.degraded);

      await room.setAudioMuted(true);
      expect(bobLink.sentControl.last.type, 'mute');
      expect(bobLink.sentControl.last.data['audioMuted'], isTrue);

      // Incoming remote mute sync updates participant snapshot.
      bobLink.simulateIncomingControl(
        const ControlChannelMessage(
          type: 'mute',
          data: <String, dynamic>{'audioMuted': true, 'videoMuted': true},
        ),
      );
      final bob = room.participants.firstWhere((p) => p.id == 'bob');
      expect(bob.audioMuted, isTrue);
      expect(bob.videoMuted, isTrue);

      await room.leave();
    });
  });
}

