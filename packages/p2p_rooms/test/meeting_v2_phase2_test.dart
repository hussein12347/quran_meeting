import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:p2p_rooms/meeting.dart';
import 'package:p2p_rooms/src/ui/meeting_v2_stage.dart';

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
  PeerLinkStatus _status = PeerLinkStatus.connecting;
  int? lastMaxBitrateKbps;
  int? lastMaxFramerate;

  @override
  PeerLinkStatus get status => _status;

  void simulateStatus(PeerLinkStatus next) {
    _status = next;
    callbacks.onStatusChanged(next);
  }

  @override
  Future<void> start() async {
    if (isInitiator) await callbacks.onOffer('offer');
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
  }) async {
    lastMaxBitrateKbps = maxBitrateKbps;
    lastMaxFramerate = maxFramerate;
  }

  @override
  Future<void> requestNegotiation() async {}

  @override
  Future<void> sendControl(ControlChannelMessage message) async {}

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
  final List<bool> adaptHistory = <bool>[];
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
  Future<void> adaptCapture({required bool isMultiPartyOrCellular}) async {
    adaptHistory.add(isMultiPartyOrCellular);
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  group('Phase 2: 3-4 party mesh, adaptive constraints, cap & UI', () {
    test('enforces max 4 participants in mesh and adapts capture on 3rd join', () async {
      final signaling = _FakeSignaling();
      final peers = _FakePeerLinkFactory();
      final media = _FakeLocalMedia();
      final errors = <String>[];

      final room = MeetingRoom(
        signaling: signaling,
        peers: peers,
        media: media,
        config: const MeetingConfig(
          localParticipantId: 'alice',
          displayName: 'Alice',
          joinToken: debugNoOpJoinToken,
        ),
      );
      final sub = room.events.listen((e) {
        if (e is MeetingErrorEvent) errors.add(e.message);
      });

      await room.join(roomCode: 'MESHROOM123456789012345678');

      // 2nd participant (1:1) -> Wi-Fi HD (isMultiPartyOrCellular == false).
      signaling.pushIncoming(
        const JoinEnvelope(
          room: 'MESHROOM123456789012345678',
          from: 'bob',
          seq: 1,
          ts: 1000,
          data: <String, dynamic>{'displayName': 'Bob'},
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(media.adaptHistory.last, isFalse);
      expect(peers.created['bob']!.lastMaxBitrateKbps, 1200);
      expect(peers.created['bob']!.lastMaxFramerate, 30);

      // 3rd participant joins -> adapts down to 640x360@24 (450 kbps).
      signaling.pushIncoming(
        const JoinEnvelope(
          room: 'MESHROOM123456789012345678',
          from: 'carol',
          seq: 1,
          ts: 1001,
          data: <String, dynamic>{'displayName': 'Carol'},
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(media.adaptHistory.last, isTrue);
      expect(peers.created['carol']!.lastMaxBitrateKbps, 450);
      expect(peers.created['carol']!.lastMaxFramerate, 24);

      // 4th participant joins -> admitted cleanly.
      signaling.pushIncoming(
        const JoinEnvelope(
          room: 'MESHROOM123456789012345678',
          from: 'dave',
          seq: 1,
          ts: 1002,
          data: <String, dynamic>{'displayName': 'Dave'},
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(room.participants.length, 4);

      // 5th participant refused by MeetingRoom cap.
      signaling.pushIncoming(
        const JoinEnvelope(
          room: 'MESHROOM123456789012345678',
          from: 'eve',
          seq: 1,
          ts: 1003,
          data: <String, dynamic>{'displayName': 'Eve'},
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(room.participants.length, 4);
      expect(errors, isNotEmpty);

      // Airplane-mode disconnect -> recover without duplicate tiles.
      peers.created['bob']!.simulateStatus(PeerLinkStatus.connected);
      peers.created['bob']!.simulateStatus(PeerLinkStatus.disconnected);
      expect(room.participants.where((p) => p.id == 'bob').length, 1);
      peers.created['bob']!.simulateStatus(PeerLinkStatus.connected);
      expect(room.participants.where((p) => p.id == 'bob').length, 1);
      expect(room.state, MeetingRoomState.connected);

      await sub.cancel();
      await room.leave();
    });

    testWidgets('MeetingV2Stage renders 1..4 tiles, mute state, and signaling offline banner',
        (tester) async {
      final signaling = _FakeSignaling();
      final peers = _FakePeerLinkFactory();
      final media = _FakeLocalMedia();

      final room = MeetingRoom(
        signaling: signaling,
        peers: peers,
        media: media,
        config: const MeetingConfig(
          localParticipantId: 'alice',
          displayName: 'Alice',
          joinToken: debugNoOpJoinToken,
        ),
      );
      await room.join(roomCode: 'UIROOM12345678901234567890');

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: MeetingV2Stage(room: room))),
      );
      expect(find.byKey(const ValueKey<String>('tile-alice')), findsOneWidget);

      for (final id in <String>['bob', 'carol', 'dave']) {
        signaling.pushIncoming(
          JoinEnvelope(
            room: 'UIROOM12345678901234567890',
            from: id,
            seq: 1,
            ts: 1000,
            data: <String, dynamic>{'displayName': id},
          ),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.text('Participants: 4'), findsOneWidget);

      // Mute button toggles local audioMuted state.
      await tester.tap(find.byTooltip('Mute'));
      await tester.pump(const Duration(milliseconds: 20));
      expect(media.isAudioMuted, isTrue);

      // Signaling offline while media connected -> visible banner.
      peers.created['bob']!.simulateStatus(PeerLinkStatus.connected);
      signaling.setState(SignalingConnectionState.reconnecting);
      await tester.pump(const Duration(milliseconds: 20));
      expect(
        find.text('Signaling offline — media continues flowing'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(room.leave);
    });
  });
}

