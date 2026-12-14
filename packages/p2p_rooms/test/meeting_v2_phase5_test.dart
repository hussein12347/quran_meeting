import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:p2p_rooms/meeting.dart';

final class _FakeWakelock implements CallWakelock {
  int acquireCount = 0;
  int releaseCount = 0;

  @override
  Future<void> acquire() async => acquireCount++;

  @override
  Future<void> release() async => releaseCount++;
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
    if (!_states.isClosed) _states.add(next);
  }

  void pushIncoming(SignalingEnvelope env) {
    if (!_envelopes.isClosed) _envelopes.add(env);
  }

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
  Future<void> disconnect() async {
    setState(SignalingConnectionState.disconnected);
    await _envelopes.close();
    await _states.close();
  }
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
  PeerLinkStatus _status = PeerLinkStatus.connecting;
  int iceRestartCount = 0;
  PeerStatsSnapshot nextSnapshot = const PeerStatsSnapshot(
    participantId: 'bob',
    timestampMs: 1,
    roundTripTimeMs: 24,
    packetsReceived: 1000,
    packetsLost: 2,
    selectedCandidateType: 'srflx',
    qualityLimitationReason: 'none',
  );

  @override
  PeerLinkStatus get status => _status;

  void simulateStatus(PeerLinkStatus next) {
    _status = next;
    callbacks.onStatusChanged(next);
  }

  @override
  Future<void> start() async {}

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
  Future<void> sendControl(ControlChannelMessage message) async {}

  @override
  Future<void> restartIce() async => iceRestartCount++;

  @override
  Future<PeerStatsSnapshot?> sampleStats() async => nextSnapshot;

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
  bool _videoMuted = false;
  final List<bool> adaptHistory = <bool>[];

  @override
  MediaStream? get stream => null;

  @override
  MediaStreamTrack? get audioTrack => null;

  @override
  MediaStreamTrack? get videoTrack => null;

  @override
  bool get isAudioMuted => false;

  @override
  bool get isVideoMuted => _videoMuted;

  @override
  Future<void> start({
    required bool audio,
    required bool video,
    bool isMultiPartyOrCellular = false,
  }) async {
    _videoMuted = !video;
  }

  @override
  Future<void> setAudioMuted(bool muted) async {}

  @override
  Future<void> setVideoMuted(bool muted) async => _videoMuted = muted;

  @override
  Future<void> switchCamera() async {}

  @override
  Future<void> adaptCapture({required bool isMultiPartyOrCellular}) async =>
      adaptHistory.add(isMultiPartyOrCellular);

  @override
  Future<void> dispose() async {}
}

void main() {
  group('Phase 5: stats, quality gate, handover grace, wakelock & soak', () {
    test('PeerStatsSnapshot maps StatsReport and evaluates 1% loss quality gate', () {
      final reports = <StatsReport>[
        StatsReport('cand-local', 'local-candidate', 1000, <String, dynamic>{
          'candidateType': 'srflx',
        }),
        StatsReport('pair-1', 'candidate-pair', 1000, <String, dynamic>{
          'nominated': true,
          'state': 'succeeded',
          'currentRoundTripTime': 0.042,
          'localCandidateId': 'cand-local',
        }),
        StatsReport('in-1', 'inbound-rtp', 1000, <String, dynamic>{
          'packetsReceived': 1000,
          'packetsLost': 5,
        }),
        StatsReport('out-1', 'outbound-rtp', 1000, <String, dynamic>{
          'qualityLimitationReason': 'bandwidth',
        }),
      ];

      final snap = PeerStatsSnapshot.fromReports(
        participantId: 'bob',
        reports: reports,
      );
      expect(snap.roundTripTimeMs, closeTo(42.0, 0.01));
      expect(snap.selectedCandidateType, 'srflx');
      expect(snap.qualityLimitationReason, 'bandwidth');
      expect(snap.packetLossRatio, closeTo(5 / 1005, 0.0001));
      expect(MeetingQualityGate.passesLossGate(snap), isTrue);
    });

    test('handover grace waits before restartIce, wakelock acquires/releases, and soak runs clean',
        () async {
      final wakelock = _FakeWakelock();
      final signaling = _FakeSignaling();
      final peers = _FakePeerLinkFactory();
      final media = _FakeLocalMedia();

      final room = MeetingRoom(
        signaling: signaling,
        peers: peers,
        media: media,
        config: MeetingConfig(
          localParticipantId: 'alice',
          displayName: 'Alice',
          joinToken: debugNoOpJoinToken,
          handoverGraceDuration: const Duration(milliseconds: 40),
          statsInterval: const Duration(milliseconds: 25),
          wakelock: wakelock,
        ),
      );

      await room.join(roomCode: 'P5ROOM12345678901234567890');
      expect(wakelock.acquireCount, 1);

      signaling.pushIncoming(
        const JoinEnvelope(
          room: 'P5ROOM12345678901234567890',
          from: 'bob',
          seq: 1,
          ts: 1000,
          data: <String, dynamic>{'displayName': 'Bob'},
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final bobLink = peers.created['bob']!;
      bobLink.simulateStatus(PeerLinkStatus.connected);

      // Handover to cellular: adapts capture & waits grace before restarting ICE.
      bobLink.simulateStatus(PeerLinkStatus.disconnected);
      await room.onTransportChanged(NetworkTransportType.cellular);
      expect(media.adaptHistory.last, isTrue);
      expect(bobLink.iceRestartCount, 0);

      await Future<void>.delayed(const Duration(milliseconds: 65));
      expect(bobLink.iceRestartCount, 1);
      bobLink.simulateStatus(PeerLinkStatus.connected);

      // Backgrounding mutes video cleanly.
      await room.onAppLifecycleChanged(isBackground: true);
      expect(media.isVideoMuted, isTrue);

      // Simulated fault-injection soak: 20 signaling drop/recover cycles + stats polling.
      for (var i = 0; i < 20; i++) {
        signaling.setState(SignalingConnectionState.reconnecting);
        await Future<void>.delayed(Duration.zero);
        expect(room.state, MeetingRoomState.degraded);
        signaling.setState(SignalingConnectionState.connected);
        await Future<void>.delayed(Duration.zero);
        expect(room.state, MeetingRoomState.connected);
      }
      final batch = await room.statsSampler!.sampleNow();
      expect(batch.length, 1);
      expect(MeetingQualityGate.passesLossGate(batch.first), isTrue);

      await room.leave();
      expect(wakelock.releaseCount, 1);
      expect(room.state, MeetingRoomState.ended);
    });
  });
}

