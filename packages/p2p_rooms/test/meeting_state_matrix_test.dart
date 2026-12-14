
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart'
    show MediaStream, MediaStreamTrack;
import 'package:p2p_rooms/p2p_rooms.dart';

import 'support/cluster.dart';
import 'support/fake_media.dart';

/// The meeting state matrix, run on three real rooms wired through in-memory
/// signalling and in-memory links, each with its own fake camera, microphone
/// and screen.
///
/// Everything above the capture layer is the production code: the room
/// protocol, the roster, the media announcements, the screen-share slot model
/// and the renegotiation bookkeeping. Only WebRTC itself is replaced, so a
/// failure here is a bug in the state machine, not in the transport.
///
/// Assertions are written against what the application can observe:
/// `room.participants` (what the UI draws), `room.remoteStreams` (what it
/// attaches to a renderer) and the events the UI reacts to.

final class Call {
  Call(this.c);

  final Cluster c;

  late Room host;
  late Room a;
  late Room b;
  late FakeMediaBackend hostMedia;
  late FakeMediaBackend aMedia;
  late FakeMediaBackend bMedia;

  List<Room> get rooms => <Room>[host, a, b];

  Room roomOf(String label) => switch (label) {
        'host' => host,
        'a' => a,
        'b' => b,
        _ => throw ArgumentError(label),
      };

  FakeMediaBackend mediaOf(String label) => switch (label) {
        'host' => hostMedia,
        'a' => aMedia,
        'b' => bMedia,
        _ => throw ArgumentError(label),
      };

  /// The entry another participant has for [id].
  ParticipantInfo member(Room observer, String id) =>
      observer.participants.firstWhere((ParticipantInfo p) => p.id == id);

  bool seesVideo(Room observer, String id) => member(observer, id).videoEnabled;

  bool seesAudio(Room observer, String id) => member(observer, id).audioEnabled;

  bool seesMuted(Room observer, String id) => member(observer, id).audioMuted;

  /// The link [from] holds towards [to] (each pair has one per side).
  Object linkOf(Room from, Room to) => c.net
      .between(from.selfId, to.selfId)
      .firstWhere((p) => p.remoteId == to.selfId);

  /// The stream a renderer would be attached to for [id] on [observer].
  MediaStreamLike? streamFor(Room observer, String id) =>
      observer.remoteStreams[id];

  /// Everyone sees every participant, all connected.
  Future<void> converged({Duration timeout = const Duration(seconds: 20)}) =>
      eventually(
        () => rooms.every((Room room) => room.participants.length == rooms.length &&
            room.participants.every((ParticipantInfo p) =>
                p.connectionState == ParticipantConnectionState.connected)),
        timeout: timeout,
        what: 'three participants connected',
      );

  Future<void> dispose() => c.dispose();
}

/// A stream handle, kept loose so the test file does not depend on WebRTC types.
typedef MediaStreamLike = Object;

Future<Call> threeWay({
  bool hostVideo = false,
  bool aVideo = false,
  bool bVideo = false,
  bool audio = true,
}) async {
  final call = Call(Cluster());
  call.hostMedia = FakeMediaBackend('host');
  call.aMedia = FakeMediaBackend('a');
  call.bMedia = FakeMediaBackend('b');
  call.host = await call.c.host(
    options: RoomOptions(
      maxParticipants: 8,
      audioEnabled: audio,
      videoEnabled: hostVideo,
      displayName: 'Host',
      screenShare: const ScreenShareSettings(
        policy: ScreenSharePolicy.anyone,
        maxConcurrent: 4,
      ),
    ),
    mediaBackend: call.hostMedia,
  );
  call.a = await call.c.join(
    call.host,
    displayName: 'A',
    mediaBackend: call.aMedia,
    audioEnabled: audio,
    videoEnabled: aVideo,
  );
  call.b = await call.c.join(
    call.host,
    displayName: 'B',
    mediaBackend: call.bMedia,
    audioEnabled: audio,
    videoEnabled: bVideo,
  );
  await call.converged();
  return call;
}

void main() {
  group('matrix: roster and session', () {
    test('three participants see each other, in join order, host flagged',
        () async {
      final call = await threeWay();
      addTearDown(call.dispose);

      for (final room in call.rooms) {
        expect(room.participants.length, 3);
        expect(
            room.participants.map((ParticipantInfo p) => p.displayName).toList(),
            <String?>['Host', 'A', 'B']);
        expect(call.member(room, room.hostId).isHost, isTrue);
        expect(room.participants.first.isHost, isTrue);
      }
    });

    test('a fourth participant joins while media is already running', () async {
      final call = await threeWay(hostVideo: true, aVideo: true);
      addTearDown(call.dispose);
      await call.host.screenShare.start();
      await eventually(() => call.a.screenShare.active.length == 1,
          what: 'share announced');

      final dMedia = FakeMediaBackend('d');
      final d = await call.c.join(call.host,
          displayName: 'D', mediaBackend: dMedia, audioEnabled: true);
      await eventually(
          () => call.rooms.every((Room r) => r.participants.length == 4) &&
              d.participants.length == 4,
          what: 'four participants everywhere');
      await eventually(
          () => d.participants
                  .where((ParticipantInfo p) => p.videoEnabled)
                  .length ==
              2,
          what: 'D sees both cameras');
      await eventually(() => d.screenShare.active.length == 1,
          what: 'D sees the running share');
    });
  });

  group('matrix: camera', () {
    test('camera off is announced to both peers and the stream is dropped',
        () async {
      final call = await threeWay(hostVideo: true);
      addTearDown(call.dispose);

      expect(call.seesVideo(call.a, call.host.selfId), isTrue);
      expect(call.seesVideo(call.b, call.host.selfId), isTrue);
      expect(call.streamFor(call.a, call.host.selfId), isNotNull);

      await call.host.disableVideo();

      await eventually(
          () =>
              !call.seesVideo(call.a, call.host.selfId) &&
              !call.seesVideo(call.b, call.host.selfId),
          what: 'peers see the camera off');

      // The contract, both halves. The camera and the microphone travel in one
      // stream, so the frame can only be dropped by removing the video track:
      // clearing the whole stream would mute the peer, which is worse than the
      // frozen frame. An assertion on `stream == null` was the wrong contract
      // and is deliberately not used here.
      for (final observer in <Room>[call.a, call.b]) {
        final attached =
            call.streamFor(observer, call.host.selfId) as MediaStream?;
        final videoTracks =
            attached?.getVideoTracks() ?? const <MediaStreamTrack>[];
        final audioTracks =
            attached?.getAudioTracks() ?? const <MediaStreamTrack>[];
        expect(videoTracks, isEmpty,
            reason: 'no video track may stay attached after the camera goes '
                'off, or the last decoded frame is what the peer keeps');
        expect(audioTracks, isNotEmpty,
            reason: 'the microphone must survive the camera going off');
      }
    });

    test('camera that stops on its own (device lost) turns off for everyone',
        () async {
      final call = await threeWay(aVideo: true);
      addTearDown(call.dispose);
      expect(call.seesVideo(call.host, call.a.selfId), isTrue);

      // The capture layer reports the track ended, the way a USB camera that
      // was unplugged or grabbed by another application does.
      call.aMedia.reportFailure(
          const P2PException(P2PErrorCode.mediaFailure, 'Video track ended'));

      await eventually(
          () =>
              !call.seesVideo(call.host, call.a.selfId) &&
              !call.seesVideo(call.b, call.a.selfId),
          timeout: const Duration(seconds: 5),
          what: 'peers stop showing a camera that died');
    });

    test('joining without a camera and turning it on later reaches both peers',
        () async {
      final call = await threeWay();
      addTearDown(call.dispose);

      expect(call.seesVideo(call.host, call.b.selfId), isFalse);
      final streamsOnHost = call.c
          .of(call.host)
          .all<RemoteStreamChanged>((RemoteStreamChanged e) =>
              e.participantId == call.b.selfId && e.stream != null)
          .length;

      await call.b.enableVideo();

      await eventually(
          () =>
              call.seesVideo(call.host, call.b.selfId) &&
              call.seesVideo(call.a, call.b.selfId),
          what: 'both peers see the late camera');
      await eventually(
          () =>
              call.c
                  .of(call.host)
                  .all<RemoteStreamChanged>((RemoteStreamChanged e) =>
                      e.participantId == call.b.selfId && e.stream != null)
                  .length >
              streamsOnHost,
          what: 'host is handed the new camera stream');
      final bToHost = call.linkOf(call.b, call.host) as dynamic;
      expect(bToHost.renegotiationRequests + bToHost.offersSent, greaterThan(0),
          reason: 'adding a track requires a renegotiation');
    });

    test('camera off then on again converges on every peer', () async {
      final call = await threeWay(hostVideo: true);
      addTearDown(call.dispose);

      await call.host.disableVideo();
      await eventually(() => !call.seesVideo(call.b, call.host.selfId),
          what: 'camera off');
      await call.host.enableVideo();
      await eventually(
          () =>
              call.seesVideo(call.a, call.host.selfId) &&
              call.seesVideo(call.b, call.host.selfId),
          what: 'camera back on');

      // One published camera track per link, no accumulation.
      final hostToA = call.linkOf(call.host, call.a) as dynamic;
      expect((hostToA.localTracks as Map<String, dynamic>).keys,
          containsAll(<String>['video']));
      expect((hostToA.localTracks as Map<String, dynamic>).length,
          lessThanOrEqualTo(2));
    });

    test('a camera that refuses to open leaves the meeting consistent',
        () async {
      final call = await threeWay();
      addTearDown(call.dispose);
      call.bMedia.videoError = const P2PException(
          P2PErrorCode.permissionDenied, 'Camera access was denied');

      await expectLater(call.b.enableVideo(), throwsA(isA<P2PException>()));

      expect(call.seesVideo(call.b, call.b.selfId), isFalse);
      expect(call.seesVideo(call.host, call.b.selfId), isFalse);
      expect(call.seesVideo(call.a, call.b.selfId), isFalse);
    });

    test('two participants turning cameras on at the same time converge',
        () async {
      final call = await threeWay();
      addTearDown(call.dispose);

      await Future.wait<void>(<Future<void>>[
        call.a.enableVideo(),
        call.b.enableVideo(),
      ]);

      await eventually(
          () =>
              call.seesVideo(call.host, call.a.selfId) &&
              call.seesVideo(call.host, call.b.selfId) &&
              call.seesVideo(call.a, call.b.selfId) &&
              call.seesVideo(call.b, call.a.selfId),
          what: 'both cameras visible to everybody');
    });
  });

  group('matrix: microphone', () {
    test('mute is announced without renegotiation', () async {
      final call = await threeWay();
      addTearDown(call.dispose);

      await call.a.muteAudio(true);
      await eventually(() => call.seesMuted(call.host, call.a.selfId),
          what: 'host sees A muted');
      await eventually(() => call.seesMuted(call.b, call.a.selfId),
          what: 'B sees A muted');
      expect(call.seesAudio(call.host, call.a.selfId), isTrue,
          reason: 'muting keeps the microphone published');

      await call.a.muteAudio(false);
      await eventually(() => !call.seesMuted(call.host, call.a.selfId),
          what: 'host sees A unmuted');
    });

    test('stopping the microphone is announced as audio off', () async {
      final call = await threeWay();
      addTearDown(call.dispose);

      await call.b.disableAudio();
      await eventually(
          () =>
              !call.seesAudio(call.host, call.b.selfId) &&
              !call.seesAudio(call.a, call.b.selfId),
          what: 'peers see the microphone off');
    });
  });

  group('matrix: screen share', () {
    test('one shares while another has a camera and a third has neither',
        () async {
      final call = await threeWay(hostVideo: true);
      addTearDown(call.dispose);

      await call.a.screenShare.start();

      await eventually(
          () =>
              call.host.screenShare.isActive(call.a.selfId) &&
              call.b.screenShare.isActive(call.a.selfId),
          what: 'share announced to both');
      await eventually(
          () =>
              call.host.screenShare.streamFor(call.a.selfId) != null &&
              call.b.screenShare.streamFor(call.a.selfId) != null,
          what: 'share stream delivered');

      // The camera of the host must survive a share from someone else.
      expect(call.seesVideo(call.b, call.host.selfId), isTrue);
      expect(call.seesVideo(call.host, call.a.selfId), isFalse);
      expect(call.streamFor(call.b, call.a.selfId), isNotNull);
    });

    test('camera and share from the same participant at the same time',
        () async {
      final call = await threeWay();
      addTearDown(call.dispose);

      await call.b.enableVideo();
      await call.b.screenShare.start();

      await eventually(
          () => call.host.screenShare.isActive(call.b.selfId) &&
              call.host.screenShare.streamFor(call.b.selfId) != null,
          what: 'host sees B sharing');
      await eventually(() => call.seesVideo(call.host, call.b.selfId),
          what: 'host still sees B camera');

      final shareStream = call.host.screenShare.streamFor(call.b.selfId)!;
      final cameraStream = call.streamFor(call.host, call.b.selfId)!;
      expect(identical(shareStream, cameraStream), isFalse,
          reason: 'share and camera must be different streams');
    });

    test('two shares at once, then one stops', () async {
      final call = await threeWay();
      addTearDown(call.dispose);

      await call.a.screenShare.start();
      await call.b.screenShare.start();
      await eventually(
          () =>
              call.host.screenShare.active.length == 2 &&
              call.a.screenShare.active.length == 2,
          what: 'two shares everywhere');

      await call.a.screenShare.stop();
      await eventually(
          () =>
              !call.host.screenShare.isActive(call.a.selfId) &&
              call.host.screenShare.isActive(call.b.selfId) &&
              call.b.screenShare.active.length == 1,
          what: 'one share left');
      expect(call.host.screenShare.streamFor(call.a.selfId), isNull,
          reason: 'a stopped share must not keep a stream attached');
    });

    test('a share that ends by itself is cleaned up everywhere', () async {
      final call = await threeWay();
      addTearDown(call.dispose);

      await call.a.screenShare.start();
      await eventually(() => call.b.screenShare.isActive(call.a.selfId),
          what: 'share announced');

      call.aMedia.captures.single.endBySystem();

      await eventually(
          () =>
              !call.a.screenShare.isSharing &&
              !call.b.screenShare.isActive(call.a.selfId) &&
              !call.host.screenShare.isActive(call.a.selfId),
          what: 'share torn down everywhere');
    });
  });

  group('matrix: participants coming and going', () {
    test('one leaves mid-call and the other two keep their media', () async {
      final call = await threeWay(hostVideo: true, bVideo: true);
      addTearDown(call.dispose);

      await call.b.leave();

      await eventually(
          () =>
              call.host.participants.length == 2 &&
              call.a.participants.length == 2,
          what: 'the leaver is gone');
      expect(call.seesVideo(call.a, call.host.selfId), isTrue);
      expect(call.streamFor(call.a, call.host.selfId), isNotNull);
      final aStream = call.streamFor(call.host, call.a.selfId);
      expect(aStream, isNotNull, reason: 'A still publishes audio');
      expect(call.seesVideo(call.host, call.a.selfId), isFalse);
    });

    test('host leaves, the room survives with a new host and working media',
        () async {
      final call = await threeWay(aVideo: true);
      addTearDown(call.dispose);

      await call.host.leave();

      await eventually(
          () =>
              call.a.participants.length == 2 &&
              call.b.participants.length == 2 &&
              call.a.hostId != call.host.selfId,
          what: 'new host elected');
      await eventually(() => call.seesVideo(call.b, call.a.selfId),
          what: 'A camera still visible after migration');
      expect(call.streamFor(call.b, call.a.selfId), isNotNull);
    });

    test('a cut connection recovers and media is republished', () async {
      final call = await threeWay(hostVideo: true);
      addTearDown(call.dispose);

      final link = call.c.link(call.host, call.a);
      call.c.net.cut(link);
      await eventually(
          () =>
              call.a.participants
                  .firstWhere((ParticipantInfo p) => p.id == call.host.selfId)
                  .connectionState !=
              ParticipantConnectionState.connected,
          what: 'link reports trouble');
      call.c.net.heal(link);

      await call.converged();
      await eventually(() => call.seesVideo(call.a, call.host.selfId),
          what: 'camera visible again after recovery');
      expect(call.streamFor(call.a, call.host.selfId), isNotNull);
    });
  });
}
