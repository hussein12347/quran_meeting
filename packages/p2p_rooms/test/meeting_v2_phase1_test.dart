import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:p2p_rooms/meeting.dart';

final class _FakeSignaling implements MeetingSignaling {
  final StreamController<SignalingEnvelope> _envelopes =
      StreamController<SignalingEnvelope>.broadcast();
  final StreamController<SignalingConnectionState> _states =
      StreamController<SignalingConnectionState>.broadcast();
  final List<SignalingEnvelope> sent = <SignalingEnvelope>[];
  final List<String> teardownLog;

  SignalingConnectionState _state = SignalingConnectionState.disconnected;

  _FakeSignaling({List<String>? teardownLog})
      : teardownLog = teardownLog ?? <String>[];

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
  Future<void> send(SignalingEnvelope envelope) async {
    if (_state != SignalingConnectionState.connected) {
      throw StateError('Signaling offline');
    }
    sent.add(envelope);
  }

  @override
  Future<void> disconnect() async {
    teardownLog.add('signaling.disconnect');
    setState(SignalingConnectionState.disconnected);
  }
}

final class _FakePeerLink implements MeetingPeerLink {
  _FakePeerLink({
    required this.remoteParticipantId,
    required this.isInitiator,
    required this.callbacks,
    required this.teardownLog,
  });

  @override
  final String remoteParticipantId;

  @override
  final bool isInitiator;

  final MeetingPeerLinkCallbacks callbacks;
  final List<String> teardownLog;
  final List<int> appliedOffers = <int>[];
  final List<int> appliedAnswers = <int>[];
  int lastSeq = -1;

  PeerLinkStatus _status = PeerLinkStatus.connecting;

  @override
  PeerLinkStatus get status => _status;

  void simulateStatus(PeerLinkStatus next) {
    _status = next;
    callbacks.onStatusChanged(next);
  }

  @override
  Future<void> start() async {
    if (isInitiator) await callbacks.onOffer('fake-offer-sdp');
  }

  @override
  Future<void> handleOffer(String sdp, {required int seq}) async {
    if (seq <= lastSeq) return;
    lastSeq = seq;
    appliedOffers.add(seq);
    await callbacks.onAnswer('fake-answer-sdp');
  }

  @override
  Future<void> handleAnswer(String sdp, {required int seq}) async {
    if (seq <= lastSeq) return;
    lastSeq = seq;
    appliedAnswers.add(seq);
  }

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
  Future<void> sendControl(ControlChannelMessage message) async {}

  @override
  Future<void> restartIce() async {}

  @override
  Future<PeerStatsSnapshot?> sampleStats() async => null;

  @override
  Future<void> close() async {
    _status = PeerLinkStatus.closed;
    teardownLog.add('peerLink.close($remoteParticipantId)');
  }
}

final class _FakePeerLinkFactory implements MeetingPeerLinkFactory {
  _FakePeerLinkFactory({List<String>? teardownLog})
      : teardownLog = teardownLog ?? <String>[];

  final List<String> teardownLog;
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
      teardownLog: teardownLog,
    );
    created[remoteParticipantId] = link;
    return link;
  }
}

final class _FakeLocalMedia implements LocalMedia {
  _FakeLocalMedia({List<String>? teardownLog})
      : teardownLog = teardownLog ?? <String>[];

  final List<String> teardownLog;
  bool _audioMuted = false;
  bool _videoMuted = false;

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
    _audioMuted = !audio;
    _videoMuted = !video;
  }

  @override
  Future<void> setAudioMuted(bool muted) async => _audioMuted = muted;

  @override
  Future<void> setVideoMuted(bool muted) async => _videoMuted = muted;

  @override
  Future<void> switchCamera() async {}

  @override
  Future<void> adaptCapture({required bool isMultiPartyOrCellular}) async {}

  @override
  Future<void> dispose() async {
    teardownLog.add('media.dispose');
  }
}

void main() {
  group('SignalingCodec', () {
    test('round-trips all 12 envelope types and rejects bad versions', () {
      final samples = <SignalingEnvelope>[
        const HelloEnvelope(
          room: 'ROOM1',
          from: 'p1',
          seq: 1,
          ts: 1000,
          data: <String, dynamic>{'resumeToken': 'rt-1'},
        ),
        const JoinEnvelope(
          room: 'ROOM1',
          from: 'p1',
          seq: 2,
          ts: 1001,
          data: <String, dynamic>{'token': 'tok', 'displayName': 'Ali'},
        ),
        const RosterEnvelope(
          room: 'ROOM1',
          from: 'server',
          seq: 3,
          ts: 1002,
          data: <String, dynamic>{
            'participants': <String>['p1', 'p2'],
            'resumeToken': 'rt-2',
          },
        ),
        const OfferEnvelope(
          room: 'ROOM1',
          from: 'p1',
          to: 'p2',
          seq: 4,
          ts: 1003,
          data: <String, dynamic>{'sdp': 'v=0'},
        ),
        const AnswerEnvelope(
          room: 'ROOM1',
          from: 'p2',
          to: 'p1',
          seq: 5,
          ts: 1004,
          data: <String, dynamic>{'sdp': 'v=0'},
        ),
        const IceEnvelope(
          room: 'ROOM1',
          from: 'p1',
          to: 'p2',
          seq: 6,
          ts: 1005,
          data: <String, dynamic>{'candidate': 'cand', 'sdpMLineIndex': 0},
        ),
        const RenegotiateEnvelope(
          room: 'ROOM1',
          from: 'p2',
          to: 'p1',
          seq: 7,
          ts: 1006,
        ),
        const PresenceEnvelope(
          room: 'ROOM1',
          from: 'p1',
          seq: 8,
          ts: 1007,
        ),
        const LeaveEnvelope(room: 'ROOM1', from: 'p1', seq: 9, ts: 1008),
        const PingEnvelope(room: 'ROOM1', from: 'p1', seq: 10, ts: 1009),
        const PongEnvelope(room: 'ROOM1', from: 'server', seq: 11, ts: 1010),
        const ErrorEnvelope(
          room: 'ROOM1',
          from: 'server',
          seq: 12,
          ts: 1011,
          data: <String, dynamic>{'code': 'full', 'message': 'Room full'},
        ),
      ];

      for (final env in samples) {
        final decoded = SignalingCodec.decode(env.encode());
        expect(decoded.type, env.type);
        expect(decoded.version, 1);
        expect(decoded.seq, env.seq);
      }

      expect(
        () => SignalingCodec.decode(
          '{"v":2,"type":"ping","room":"R","from":"p1","seq":1,"ts":1}',
        ),
        throwsFormatException,
      );
    });

    test('generates 128-bit base32 room codes and hashes (appId, roomCode)', () {
      final code1 = SignalingCodec.generateRoomCode();
      final code2 = SignalingCodec.generateRoomCode();
      expect(code1.length, 26);
      expect(code1, isNot(code2));
      expect(
        SignalingCodec.deriveTopicHash('quran_meeting', code1.toLowerCase()),
        SignalingCodec.deriveTopicHash('quran_meeting', code1),
      );
    });
  });

  group('SignalingBackoffSchedule', () {
    test('caps at 30s with +-20% jitter bounds', () {
      final sched = SignalingBackoffSchedule(random: Random(7));
      final base = <int>[1, 2, 4, 8, 16, 30, 30];
      for (var i = 1; i <= base.length; i++) {
        final d = sched.delayFor(i).inMilliseconds;
        final expected = base[i - 1] * 1000;
        expect(d, greaterThanOrEqualTo((expected * 0.8).floor()));
        expect(d, lessThanOrEqualTo((expected * 1.2).ceil()));
      }
    });
  });

  group('InitiatorPolicy', () {
    test('eliminates glare across pairs by lexicographical order', () {
      expect(
        InitiatorPolicy.isInitiator(
          localParticipantId: 'alice',
          remoteParticipantId: 'bob',
        ),
        isTrue,
      );
      expect(
        InitiatorPolicy.isInitiator(
          localParticipantId: 'bob',
          remoteParticipantId: 'alice',
        ),
        isFalse,
      );
    });
  });

  group('MeetingRoom state machine & teardown', () {
    test('handles 1:1 call, seq dedup, signaling outage -> degraded, and strict teardown', () async {
      final teardownLog = <String>[];
      final signaling = _FakeSignaling(teardownLog: teardownLog);
      final peers = _FakePeerLinkFactory(teardownLog: teardownLog);
      final media = _FakeLocalMedia(teardownLog: teardownLog);

      final states = <MeetingRoomState>[];
      final room = MeetingRoom(
        signaling: signaling,
        peers: peers,
        media: media,
        config: MeetingConfig(
          localParticipantId: 'alice',
          displayName: 'Alice',
          joinToken: debugNoOpJoinToken,
          onDisposeRenderers: () async => teardownLog.add('renderers.dispose'),
        ),
      );
      final sub = room.events.listen((e) {
        if (e is MeetingStateChanged) states.add(e.current);
      });

      await room.join(roomCode: 'TESTROOM123456789012345678');
      expect(room.state, MeetingRoomState.waiting);

      // Peer bob joins; alice < bob so alice initiates.
      signaling.pushIncoming(
        const JoinEnvelope(
          room: 'TESTROOM123456789012345678',
          from: 'bob',
          seq: 1,
          ts: 1000,
          data: <String, dynamic>{'displayName': 'Bob'},
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(peers.created['bob']?.isInitiator, isTrue);
      expect(room.state, MeetingRoomState.connecting);

      // Out-of-order / duplicate seq=1 ignored; newer seq=2 answer applied.
      signaling.pushIncoming(
        const AnswerEnvelope(
          room: 'TESTROOM123456789012345678',
          from: 'bob',
          to: 'alice',
          seq: 1,
          ts: 1001,
          data: <String, dynamic>{'sdp': 'stale'},
        ),
      );
      signaling.pushIncoming(
        const AnswerEnvelope(
          room: 'TESTROOM123456789012345678',
          from: 'bob',
          to: 'alice',
          seq: 2,
          ts: 1002,
          data: <String, dynamic>{'sdp': 'fresh'},
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(peers.created['bob']?.appliedAnswers, <int>[2]);

      peers.created['bob']!.simulateStatus(PeerLinkStatus.connected);
      expect(room.state, MeetingRoomState.connected);

      // Signaling dies mid-call -> degraded (media keeps flowing, single tile).
      signaling.setState(SignalingConnectionState.reconnecting);
      await Future<void>.delayed(Duration.zero);
      expect(room.state, MeetingRoomState.degraded);
      expect(room.participants.where((p) => p.id == 'bob').length, 1);

      // Signaling recovers -> connected without rejoin.
      signaling.setState(SignalingConnectionState.connected);
      await Future<void>.delayed(Duration.zero);
      expect(room.state, MeetingRoomState.connected);

      // Strict teardown order on leave().
      await room.leave();
      expect(room.state, MeetingRoomState.ended);
      expect(teardownLog, <String>[
        'signaling.disconnect',
        'peerLink.close(bob)',
        'media.dispose',
        'renderers.dispose',
      ]);

      expect(
        states,
        containsAllInOrder(<MeetingRoomState>[
          MeetingRoomState.joining,
          MeetingRoomState.waiting,
          MeetingRoomState.connecting,
          MeetingRoomState.connected,
          MeetingRoomState.degraded,
          MeetingRoomState.connected,
          MeetingRoomState.ended,
        ]),
      );
      await sub.cancel();
    });
  });
}

