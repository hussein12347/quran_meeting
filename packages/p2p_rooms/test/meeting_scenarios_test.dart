import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';

import 'room_protocol_test.dart' show converged, p2pError;
import 'support/cluster.dart';

// Scenario tests for the meeting surface: simultaneous screen shares, share
// lifecycle against joins, leaves and host migration, capture and publish
// failures, and recovery of the transport under an active share.
//
// They run the real room protocol over in-memory links with a fake screen
// capture backend, so they prove the coordination logic (slots, announces,
// revocation, migration, retries) but not WebRTC media itself; media runs in
// example/integration_test on real devices.

final class FakeScreenCapture implements ScreenCapture {
  FakeScreenCapture(this.streamId, {this.hasAudio = false});

  final Completer<void> _ended = Completer<void>();

  @override
  final String streamId;

  @override
  final bool hasAudio;

  @override
  int? get width => 1920;

  @override
  int? get height => 1080;

  @override
  Future<void> get ended => _ended.future;

  /// Simulates the operating system ending the capture (browser bar, OS
  /// dialog, revoked permission).
  void endBySystem() {
    if (!_ended.isCompleted) _ended.complete();
  }
}

final class FakeScreenShareBackend implements ScreenShareBackend {
  int captures = 0;
  int publishes = 0;
  int unpublishes = 0;
  int _seq = 0;
  Object? captureError;
  Object? publishError;
  final List<FakeScreenCapture> created = <FakeScreenCapture>[];

  @override
  Future<ScreenCapture> capture(ScreenCaptureOptions options) async {
    final error = captureError;
    if (error != null) throw error;
    captures++;
    final capture = FakeScreenCapture('fake-screen-${_seq++}');
    created.add(capture);
    return capture;
  }

  @override
  Future<void> publish(
      ScreenCapture capture, ScreenCaptureOptions options) async {
    final error = publishError;
    if (error != null) throw error;
    publishes++;
  }

  @override
  Future<void> unpublish(ScreenCapture capture) async {
    unpublishes++;
  }

  @override
  void setPaused(ScreenCapture capture, bool paused) {}
}

const RoomOptions _shareRoomOptions = RoomOptions(
  screenShare:
      ScreenShareSettings(policy: ScreenSharePolicy.anyone, maxConcurrent: 4),
);

void main() {
  late Cluster c;

  setUp(() => c = Cluster());
  tearDown(() => c.dispose());

  group('simultaneous screen shares', () {
    test('two participants share at once and everybody sees both', () async {
      final hostBackend = FakeScreenShareBackend();
      final guestBackend = FakeScreenShareBackend();
      final host = await c.host(
          options: _shareRoomOptions, screenShareBackend: hostBackend);
      final guest =
          await c.join(host, screenShareBackend: guestBackend);
      await eventually(() => converged(<Room>[host, guest]));

      await host.screenShare.start();
      await guest.screenShare.start();

      await eventually(
          () => host.screenShare.active.length == 2 &&
              guest.screenShare.active.length == 2,
          what: 'both shares announced everywhere');
      expect(host.screenShare.slotHolders,
          containsAll(<String>[host.selfId, guest.selfId]));

      final startedOnGuest = await c.of(guest).next<ScreenShareStarted>(
          (ScreenShareStarted e) => e.info.participantId == host.selfId);
      expect(startedOnGuest.info.streamId, isNotEmpty);
      await c.of(host).next<ScreenShareStarted>(
          (ScreenShareStarted e) => e.info.participantId == guest.selfId);
    });

    test('the slot limit refuses an extra sharer', () async {
      const options = RoomOptions(
        screenShare: ScreenShareSettings(
            policy: ScreenSharePolicy.anyone, maxConcurrent: 2),
      );
      final host = await c.host(
          options: options, screenShareBackend: FakeScreenShareBackend());
      final a = await c.join(host, screenShareBackend: FakeScreenShareBackend());
      final b = await c.join(host, screenShareBackend: FakeScreenShareBackend());
      await eventually(() => converged(<Room>[host, a, b]));

      await host.screenShare.start();
      await a.screenShare.start();
      await eventually(() => b.screenShare.active.length == 2,
          what: 'two shares visible');

      await expectLater(b.screenShare.start(),
          p2pError(<P2PErrorCode>[P2PErrorCode.resourceBusy]));
      expect(b.screenShare.isSharing, isFalse);
      expect(host.screenShare.slotHolders, hasLength(2),
          reason: 'a refused share does not hold a slot');
    });

    test('a stopping sharer frees the slot and notifies everyone', () async {
      const options = RoomOptions(
        screenShare: ScreenShareSettings(
            policy: ScreenSharePolicy.anyone, maxConcurrent: 1),
      );
      final host = await c.host(
          options: options, screenShareBackend: FakeScreenShareBackend());
      final guestBackend = FakeScreenShareBackend();
      final guest = await c.join(host, screenShareBackend: guestBackend);
      await eventually(() => converged(<Room>[host, guest]));

      await guest.screenShare.start();
      await eventually(() => host.screenShare.active.isNotEmpty,
          what: 'share announced');
      await expectLater(host.screenShare.start(),
          p2pError(<P2PErrorCode>[P2PErrorCode.resourceBusy]));

      await guest.screenShare.stop();
      final stopped = await c.of(host).next<ScreenShareStopped>(
          (ScreenShareStopped e) => e.participantId == guest.selfId);
      expect(stopped.reason, ScreenShareEndReason.stopped);
      await eventually(() => host.screenShare.active.isEmpty,
          what: 'share cleared');

      await host.screenShare.start();
      expect(host.screenShare.isSharing, isTrue,
          reason: 'the freed slot can be taken');
      expect(guestBackend.unpublishes, 1);
    });

    test('the operating system ending the capture stops the share', () async {
      final backend = FakeScreenShareBackend();
      final host = await c.host(
          options: _shareRoomOptions, screenShareBackend: backend);
      final guest = await c.join(host);
      await eventually(() => converged(<Room>[host, guest]));

      await host.screenShare.start();
      await eventually(() => guest.screenShare.active.isNotEmpty,
          what: 'share announced');

      backend.created.single.endBySystem();
      final stopped = await c.of(guest).next<ScreenShareStopped>(
          (ScreenShareStopped e) => e.participantId == host.selfId);
      expect(stopped.reason, ScreenShareEndReason.stopped);
      expect(host.screenShare.isSharing, isFalse);
      await eventually(() => guest.screenShare.active.isEmpty,
          what: 'share cleared everywhere');
    });
  });

  group('shares against membership changes', () {
    test('a participant leaving mid-share drops the share everywhere',
        () async {
      final host = await c.host(
          options: _shareRoomOptions, screenShareBackend: FakeScreenShareBackend());
      final guest = await c.join(host, screenShareBackend: FakeScreenShareBackend());
      await eventually(() => converged(<Room>[host, guest]));

      await guest.screenShare.start();
      await eventually(() => host.screenShare.active.isNotEmpty,
          what: 'share announced');

      await guest.leave();
      final stopped = await c.of(host).next<ScreenShareStopped>(
          (ScreenShareStopped e) => e.participantId == guest.selfId);
      expect(stopped.reason, ScreenShareEndReason.left);
      await eventually(() => host.screenShare.active.isEmpty,
          what: 'share cleared');
      expect(host.screenShare.slotHolders, isEmpty,
          reason: 'the slot of the departed sharer is freed');
    });

    test('a late joiner learns about shares that are already active',
        () async {
      final host = await c.host(
          options: _shareRoomOptions, screenShareBackend: FakeScreenShareBackend());
      final a = await c.join(host, screenShareBackend: FakeScreenShareBackend());
      await eventually(() => converged(<Room>[host, a]));

      await host.screenShare.start();
      await a.screenShare.start();
      await eventually(() => host.screenShare.active.length == 2,
          what: 'two shares running');

      final late = await c.join(host);
      await eventually(() => converged(<Room>[host, a, late]));
      await eventually(
          () => late.screenShare.active.length == 2,
          what: 'late joiner caught up with both shares');
      final ids = late.screenShare.active
          .map((ScreenShareInfo info) => info.participantId)
          .toSet();
      expect(ids, containsAll(<String>[host.selfId, a.selfId]));
    });

    test('a new link to a sharer does not duplicate the share', () async {
      final host = await c.host(
          options: _shareRoomOptions, screenShareBackend: FakeScreenShareBackend());
      final guest = await c.join(host, screenShareBackend: FakeScreenShareBackend());
      await eventually(() => converged(<Room>[host, guest]));

      await guest.screenShare.start();
      await eventually(() => host.screenShare.active.length == 1,
          what: 'share announced');
      final startsBefore =
          c.of(host).all<ScreenShareStarted>().length;

      // Rebuild the transport under the share.
      c.net.breakLink(c.link(host, guest));
      await c.of(guest).next<Reconnected>(
          (Reconnected e) => e.participantId == host.selfId,
          timeout: const Duration(seconds: 30));
      await eventually(() => converged(<Room>[host, guest]),
          timeout: const Duration(seconds: 30));

      expect(host.screenShare.active, hasLength(1),
          reason: 'the share survives a rebuilt connection');
      expect(c.of(host).all<ScreenShareStarted>(), hasLength(startsBefore),
          reason: 'a re-announced share is not reported twice');
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('host migration keeps every running share', () async {
      final host = await c.host(
          options: _shareRoomOptions, screenShareBackend: FakeScreenShareBackend());
      final a = await c.join(host, screenShareBackend: FakeScreenShareBackend());
      final b = await c.join(host);
      await eventually(() => converged(<Room>[host, a, b]));

      await host.screenShare.start();
      await a.screenShare.start();
      await eventually(() => b.screenShare.active.length == 2,
          what: 'both shares visible to b');

      await host.leave();
      final hostChanged = await c
          .of(b)
          .next<HostChanged>((HostChanged _) => true);
      expect(hostChanged.hostId, a.selfId,
          reason: 'the longest-standing participant takes over');

      // The leaving host's share ends; the other share survives the
      // migration and stays manageable for the new host.
      await eventually(() => b.screenShare.active.length == 1,
          what: 'one share remains after the host left');
      expect(b.screenShare.active.single.participantId, a.selfId);
      expect(a.screenShare.isSharing, isTrue);
      expect(a.screenShare.slotHolders, contains(a.selfId),
          reason: 'the new host kept the slot table');

      await a.screenShare.stop();
      await eventually(() => b.screenShare.active.isEmpty,
          what: 'the share can still be stopped after migration');
    });

    test('the host can revoke a share and the slot frees up', () async {
      final host = await c.host(
          options: _shareRoomOptions, screenShareBackend: FakeScreenShareBackend());
      final guestBackend = FakeScreenShareBackend();
      final guest = await c.join(host, screenShareBackend: guestBackend);
      await eventually(() => converged(<Room>[host, guest]));

      await guest.screenShare.start();
      await eventually(() => host.screenShare.active.isNotEmpty,
          what: 'share announced');

      await host.screenShare.stopParticipant(guest.selfId);
      final revokedOnGuest = await c.of(guest).next<ScreenShareStopped>(
          (ScreenShareStopped e) =>
              e.participantId == guest.selfId &&
              e.reason == ScreenShareEndReason.revoked);
      expect(revokedOnGuest.participantId, guest.selfId);
      await eventually(() => !guest.screenShare.isSharing,
          what: 'guest stopped');
      await eventually(() => host.screenShare.active.isEmpty,
          what: 'share cleared on the host');
      expect(host.screenShare.slotHolders, isEmpty);
      expect(guestBackend.unpublishes, 1,
          reason: 'the revoked capture was unpublished');

      // The revoked participant may ask again.
      await guest.screenShare.start();
      await eventually(() => host.screenShare.active.length == 1,
          what: 'a fresh share after a revoke works');
    });
  });

  group('share failures and toggling', () {
    test('a denied capture permission does not hold a slot', () async {
      final host = await c.host(options: _shareRoomOptions);
      final backend = FakeScreenShareBackend()
        ..captureError = const P2PException(
            P2PErrorCode.permissionDenied, 'Screen capture was not allowed');
      final guest = await c.join(host, screenShareBackend: backend);
      await eventually(() => converged(<Room>[host, guest]));

      await expectLater(guest.screenShare.start(),
          p2pError(<P2PErrorCode>[P2PErrorCode.permissionDenied]));
      expect(guest.screenShare.isSharing, isFalse);
      await eventually(() => host.screenShare.slotHolders.isEmpty,
          what: 'slot released after the failure');

      backend.captureError = null;
      await guest.screenShare.start();
      expect(guest.screenShare.isSharing, isTrue,
          reason: 'sharing works once permission is granted');
      await eventually(() => host.screenShare.active.length == 1,
          what: 'share announced');
    });

    test('a publish failure rolls the share back cleanly', () async {
      final host = await c.host(options: _shareRoomOptions);
      final backend = FakeScreenShareBackend()
        ..publishError = const P2PException(
            P2PErrorCode.connectionFailed, 'no peer connection');
      final guest = await c.join(host, screenShareBackend: backend);
      await eventually(() => converged(<Room>[host, guest]));

      await expectLater(guest.screenShare.start(),
          p2pError(<P2PErrorCode>[P2PErrorCode.connectionFailed]));
      expect(guest.screenShare.isSharing, isFalse);
      await eventually(() => host.screenShare.slotHolders.isEmpty,
          what: 'slot released after a publish failure');
      expect(backend.unpublishes, 1,
          reason: 'the failed capture was unpublished');

      backend.publishError = null;
      await guest.screenShare.start();
      expect(guest.screenShare.isSharing, isTrue);
    });

    test('rapid start and stop cycles settle in a consistent state',
        () async {
      final host = await c.host(options: _shareRoomOptions);
      final backend = FakeScreenShareBackend();
      final guest = await c.join(host, screenShareBackend: backend);
      await eventually(() => converged(<Room>[host, guest]));

      for (var i = 0; i < 5; i++) {
        await guest.screenShare.start();
        await guest.screenShare.stop();
      }
      await eventually(() => host.screenShare.active.isEmpty,
          what: 'no share left behind');
      expect(host.screenShare.slotHolders, isEmpty);
      expect(guest.screenShare.isSharing, isFalse);

      await guest.screenShare.start();
      await eventually(() => host.screenShare.active.length == 1,
          what: 'sharing still works after rapid toggling');
    });

    test('starting twice concurrently is refused', () async {
      final host = await c.host(
          options: _shareRoomOptions, screenShareBackend: FakeScreenShareBackend());
      await expectLater(
        Future.wait(<Future<Object>>[
          host.screenShare.start(),
          host.screenShare.start(),
        ]),
        p2pError(<P2PErrorCode>[P2PErrorCode.resourceBusy]),
      );
      expect(host.screenShare.isSharing, isTrue);
    });
  });

  group('large meetings', () {
    test('eight participants with two shares converge', () async {
      final host = await c.host(
          options: const RoomOptions(
            maxParticipants: 12,
            screenShare: ScreenShareSettings(
                policy: ScreenSharePolicy.anyone, maxConcurrent: 4),
          ),
          screenShareBackend: FakeScreenShareBackend());
      final sharerBackend = FakeScreenShareBackend();
      final guests = <Room>[
        for (var i = 0; i < 7; i++)
          await c.join(host,
              screenShareBackend:
                  i == 0 ? sharerBackend : null),
      ];
      final all = <Room>[host, ...guests];
      await eventually(() => converged(all),
          timeout: const Duration(seconds: 60), what: 'full mesh of eight');

      await host.screenShare.start();
      await guests.first.screenShare.start();
      await eventually(
          () => all.every((Room room) => room.screenShare.active.length == 2),
          timeout: const Duration(seconds: 60),
          what: 'both shares visible to all eight');

      await guests.first.leave();
      await eventually(
          () => host.screenShare.active.length == 1 &&
              host.info.participants.length == 7,
          timeout: const Duration(seconds: 60),
          what: 'departed sharer cleaned up');
      expect(host.screenShare.slotHolders, contains(host.selfId));
    }, timeout: const Timeout(Duration(seconds: 120)));
  });
}
