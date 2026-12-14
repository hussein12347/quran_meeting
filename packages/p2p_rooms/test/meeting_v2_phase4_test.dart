import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:p2p_rooms/meeting.dart';
import 'package:p2p_rooms/src/ui/meeting_v2_stage.dart';

final class _FakeTrack implements MediaStreamTrack {
  _FakeTrack(this.id);

  @override
  final String id;

  bool stopped = false;

  @override
  void Function()? onEnded;

  @override
  Future<void> stop() async {
    stopped = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

final class _FakeMediaStream implements MediaStream {
  _FakeMediaStream(this.id, this._track);

  @override
  final String id;

  final _FakeTrack _track;
  bool disposed = false;

  @override
  List<MediaStreamTrack> getVideoTracks() => <MediaStreamTrack>[_track];

  @override
  Future<void> dispose() async {
    disposed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

final class _FakeScreenSharePlatform implements ScreenSharePlatform {
  _FakeScreenSharePlatform({required this.isSupported, this.unsupportedReason});

  @override
  final bool isSupported;

  @override
  final String? unsupportedReason;

  int fgsStartCount = 0;
  int fgsStopCount = 0;
  bool fgsActive = false;
  final List<_FakeTrack> createdTracks = <_FakeTrack>[];
  final List<_FakeMediaStream> createdStreams = <_FakeMediaStream>[];

  @override
  Future<void> startForegroundService() async {
    fgsStartCount++;
    fgsActive = true;
  }

  @override
  Future<void> stopForegroundService() async {
    fgsStopCount++;
    fgsActive = false;
  }

  @override
  Future<MediaStream> getDisplayMedia() async {
    final idx = createdTracks.length;
    final track = _FakeTrack('screen-track-$idx');
    final stream = _FakeMediaStream('screen-stream-$idx', track);
    createdTracks.add(track);
    createdStreams.add(stream);
    return stream;
  }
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

  @override
  Future<void> connect({
    required String roomCode,
    required String localParticipantId,
    required JoinTokenProvider joinToken,
    String? displayName,
  }) async {
    _state = SignalingConnectionState.connected;
    _states.add(_state);
  }

  @override
  Future<void> send(SignalingEnvelope envelope) async {}

  @override
  Future<void> disconnect() async {
    _state = SignalingConnectionState.disconnected;
    if (!_states.isClosed) {
      _states.add(_state);
    }
    await _envelopes.close();
    await _states.close();
  }
}

final class _FakePeerLinkFactory implements MeetingPeerLinkFactory {
  @override
  Future<MeetingPeerLink> create({
    required String localParticipantId,
    required String remoteParticipantId,
    required RtcConfig rtcConfig,
    required MeetingPeerLinkCallbacks callbacks,
  }) async =>
      throw UnimplementedError();
}

final class _FakeLocalMedia implements LocalMedia {
  @override
  MediaStream? get stream => null;

  @override
  MediaStreamTrack? get audioTrack => null;

  @override
  MediaStreamTrack? get videoTrack => null;

  @override
  bool get isAudioMuted => false;

  @override
  bool get isVideoMuted => false;

  @override
  Future<void> start({
    required bool audio,
    required bool video,
    bool isMultiPartyOrCellular = false,
  }) async {}

  @override
  Future<void> setAudioMuted(bool muted) async {}

  @override
  Future<void> setVideoMuted(bool muted) async {}

  @override
  Future<void> switchCamera() async {}

  @override
  Future<void> adaptCapture({required bool isMultiPartyOrCellular}) async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  group('Phase 4: Android screen share & iOS ReplayKit gate', () {
    test('start and stop screen share 10 times leaves 0 orphaned tracks or FGS', () async {
      final platform = _FakeScreenSharePlatform(isSupported: true);
      final share = MeetingScreenShare(platform: platform);
      final room = MeetingRoom(
        signaling: _FakeSignaling(),
        peers: _FakePeerLinkFactory(),
        media: _FakeLocalMedia(),
        screenShare: share,
        config: const MeetingConfig(
          localParticipantId: 'alice',
          displayName: 'Alice',
          joinToken: debugNoOpJoinToken,
        ),
      );
      await room.join(roomCode: 'P4ROOM12345678901234567890');

      for (var i = 0; i < 10; i++) {
        await room.startScreenShare();
        expect(room.isScreenSharing, isTrue);
        expect(platform.fgsActive, isTrue);
        await room.stopScreenShare();
        expect(room.isScreenSharing, isFalse);
        expect(platform.fgsActive, isFalse);
      }

      expect(platform.fgsStartCount, 10);
      expect(platform.fgsStopCount, 10);
      expect(platform.createdTracks.every((t) => t.stopped), isTrue);
      expect(platform.createdStreams.every((s) => s.disposed), isTrue);

      // External MediaProjection.onStop (system chip) also cleans up.
      await room.startScreenShare();
      expect(room.isScreenSharing, isTrue);
      await share.handleSystemStop();
      expect(room.isScreenSharing, isFalse);
      expect(platform.fgsActive, isFalse);

      await room.leave();
    });

    testWidgets('iOS disables screen-share button with ReplayKit explanation',
        (tester) async {
      final iosShare = MeetingScreenShare(
        platform: _FakeScreenSharePlatform(
          isSupported: false,
          unsupportedReason:
              'Screen sharing on iOS requires a ReplayKit Broadcast Upload Extension.',
        ),
      );
      final room = MeetingRoom(
        signaling: _FakeSignaling(),
        peers: _FakePeerLinkFactory(),
        media: _FakeLocalMedia(),
        screenShare: iosShare,
        config: const MeetingConfig(
          localParticipantId: 'alice',
          displayName: 'Alice',
          joinToken: debugNoOpJoinToken,
        ),
      );
      await room.join(roomCode: 'IOSROOM1234567890123456789');

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: MeetingV2Stage(room: room))),
      );

      final shareBtn = find.widgetWithIcon(IconButton, Icons.screen_share);
      expect(shareBtn, findsOneWidget);
      final buttonWidget = tester.widget<IconButton>(shareBtn);
      expect(buttonWidget.onPressed, isNull);
      expect(
        buttonWidget.tooltip,
        contains('ReplayKit Broadcast Upload Extension'),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(room.leave);
    });
  });
}
