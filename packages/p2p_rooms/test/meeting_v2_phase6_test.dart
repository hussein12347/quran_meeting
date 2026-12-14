import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:p2p_rooms/meeting.dart';

import 'support/fake_media.dart';

final class _FakeSignaling implements MeetingSignaling {
  final StreamController<SignalingEnvelope> _env =
      StreamController<SignalingEnvelope>.broadcast();
  final StreamController<SignalingConnectionState> _state =
      StreamController<SignalingConnectionState>.broadcast();

  @override
  Stream<SignalingEnvelope> get envelopes => _env.stream;

  @override
  Stream<SignalingConnectionState> get connectionState => _state.stream;

  @override
  SignalingConnectionState get currentState =>
      SignalingConnectionState.disconnected;

  @override
  Future<void> connect({
    required String roomCode,
    required String localParticipantId,
    required JoinTokenProvider joinToken,
    String? displayName,
  }) async {}

  @override
  Future<void> send(SignalingEnvelope envelope) async {}

  @override
  Future<void> disconnect() async {
    await _env.close();
    await _state.close();
  }
}

final class _FakePeerLinkFactory implements MeetingPeerLinkFactory {
  @override
  Future<MeetingPeerLink> create({
    required String localParticipantId,
    required String remoteParticipantId,
    required RtcConfig rtcConfig,
    required MeetingPeerLinkCallbacks callbacks,
  }) =>
      throw UnimplementedError('SFU mode does not create mesh peer links');
}

final class _FakeLocalMedia implements LocalMedia {
  MediaStream? _stream;
  MediaStreamTrack? _audio;
  MediaStreamTrack? _video;
  bool _audioMuted = false;
  bool _videoMuted = false;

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
    final s = FakeStream('local-sfu');
    if (audio) {
      _audio = FakeTrack('audio', 'a-1');
      await s.addTrack(_audio!);
    }
    if (video) {
      _video = FakeTrack('video', 'v-1');
      await s.addTrack(_video!);
    }
    _stream = s;
  }

  @override
  Future<void> setAudioMuted(bool muted) async {
    _audioMuted = muted;
  }

  @override
  Future<void> setVideoMuted(bool muted) async {
    _videoMuted = muted;
  }

  @override
  Future<void> switchCamera() async {}

  @override
  Future<void> adaptCapture({required bool isMultiPartyOrCellular}) async {}

  @override
  Future<void> dispose() async {
    await _stream?.dispose();
    _stream = null;
  }
}

final class _FakeSfuSession implements SfuSession {
  final StreamController<List<MeetingParticipant>> _participants =
      StreamController<List<MeetingParticipant>>.broadcast();
  final StreamController<String> _errors =
      StreamController<String>.broadcast();

  bool connected = false;
  bool disconnected = false;
  String? lastRoomCode;
  String? lastToken;
  final List<String> publishedKinds = <String>[];
  final List<String> unpublishedKinds = <String>[];
  final Map<String, bool> mutedByKind = <String, bool>{};

  @override
  Stream<List<MeetingParticipant>> get remoteParticipants =>
      _participants.stream;

  @override
  Stream<String> get errors => _errors.stream;

  @override
  Future<void> connect({
    required String roomCode,
    required String localParticipantId,
    required String token,
    String? displayName,
  }) async {
    connected = true;
    lastRoomCode = roomCode;
    lastToken = token;
  }

  void pushRemotes(List<MeetingParticipant> list) {
    _participants.add(list);
  }

  @override
  Future<void> publishTrack(MediaStreamTrack track,
      {required String kind}) async {
    publishedKinds.add(kind);
  }

  @override
  Future<void> unpublishTrack({required String kind}) async {
    unpublishedKinds.add(kind);
  }

  @override
  Future<void> setMuted({required String kind, required bool muted}) async {
    mutedByKind[kind] = muted;
  }

  @override
  Future<void> disconnect() async {
    disconnected = true;
    await _participants.close();
    await _errors.close();
  }
}

void main() {
  test('Phase 6 SFU transport supports >4 participants and clean teardown',
      () async {
    final sfu = _FakeSfuSession();
    final media = _FakeLocalMedia();
    final room = MeetingRoom(
      signaling: _FakeSignaling(),
      peers: _FakePeerLinkFactory(),
      media: media,
      config: MeetingConfig(
        localParticipantId: 'self',
        joinToken: (room) async => 'sfu-token-$room',
        transport: SfuMeetingTransport(
          sfuUrl: Uri.parse('wss://sfu.example.com'),
          createSession: () => sfu,
          maxParticipants: 10,
        ),
      ),
    );

    final events = <MeetingEvent>[];
    final sub = room.events.listen(events.add);

    await room.join(roomCode: 'MZXW6YTBOI======', audio: true, video: true);
    expect(room.topologyMode, MeetingTopologyMode.sfu);
    expect(sfu.connected, isTrue);
    expect(sfu.lastToken, 'sfu-token-MZXW6YTBOI======');
    expect(sfu.publishedKinds, containsAll(<String>['audio', 'video']));

    sfu.pushRemotes(<MeetingParticipant>[
      for (var i = 1; i <= 5; i++)
        MeetingParticipant(
          id: 'peer-$i',
          isSelf: false,
          linkStatus: PeerLinkStatus.connected,
        ),
    ]);
    await Future<void>.delayed(Duration.zero);

    expect(room.participants.length, 6);
    expect(room.state, MeetingRoomState.connected);

    await room.setAudioMuted(true);
    await room.setVideoMuted(true);
    expect(sfu.mutedByKind['audio'], isTrue);
    expect(sfu.mutedByKind['video'], isTrue);

    await room.leave();
    expect(sfu.disconnected, isTrue);
    expect(room.state, MeetingRoomState.ended);
    await sub.cancel();
  });

  test('MeetingEnvConfig & EnvTurnCredentialSource assemble TURN without hardcoding',
      () async {
    const env = MeetingEnvConfig(
      turnUrl: 'turn:turn.example.com:3478',
      turnUsername: 'u1',
      turnPassword: 'p1',
    );
    final rtc = env.toRtcConfig();
    final pcConfig = await rtc.toPeerConnectionConfiguration();
    final iceServers = pcConfig['iceServers'] as List<dynamic>;
    expect(iceServers.length, 4); // 3 default STUN + 1 TURN

    const emptyEnv = MeetingEnvConfig();
    final emptyPc = await emptyEnv.toRtcConfig().toPeerConnectionConfiguration();
    expect((emptyPc['iceServers'] as List<dynamic>).length, 3);

    // Verify ReplayKit opt-in flag on iOS vs default disabled.
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      expect(WebRtcScreenSharePlatform().isSupported, isFalse);
      expect(
        WebRtcScreenSharePlatform(iosReplayKitConfigured: true).isSupported,
        isTrue,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
