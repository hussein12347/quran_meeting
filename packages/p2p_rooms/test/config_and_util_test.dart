import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:p2p_rooms/src/util/async_lock.dart';
import 'package:p2p_rooms/src/util/event_hub.dart';

Matcher invalid() => throwsA(predicate((Object e) =>
    e is P2PException && e.code == P2PErrorCode.invalidConfiguration));

void main() {
  group('RetryPolicy', () {
    test('grows exponentially up to the cap', () {
      const policy = RetryPolicy(
          initialDelay: Duration(seconds: 1),
          maxDelay: Duration(seconds: 10),
          multiplier: 2);
      expect(policy.delayFor(1), const Duration(seconds: 1));
      expect(policy.delayFor(2), const Duration(seconds: 2));
      expect(policy.delayFor(3), const Duration(seconds: 4));
      expect(policy.delayFor(5), const Duration(seconds: 10));
      expect(policy.delayFor(50), const Duration(seconds: 10));
    });

    test('jitter stays within bounds', () {
      const policy = RetryPolicy(jitter: 0.25);
      final random = Random(1);
      for (var i = 0; i < 100; i++) {
        final ms = policy.delayFor(3, random: random).inMilliseconds;
        expect(ms, inInclusiveRange(3000, 5000));
      }
    });

    test('validation', () {
      const RetryPolicy().validate();
      expect(() => const RetryPolicy(maxAttempts: -1).validate(), invalid());
      expect(() => const RetryPolicy(multiplier: 0.5).validate(), invalid());
      expect(() => const RetryPolicy(jitter: 2).validate(), invalid());
      expect(
          () => const RetryPolicy(
                  initialDelay: Duration(seconds: 5),
                  maxDelay: Duration(seconds: 1))
              .validate(),
          invalid());
      RetryPolicy.none.validate();
    });
  });

  group('IceConfig', () {
    test('default needs no external server', () {
      const config = IceConfig();
      config.validate();
      expect(config.servers, isEmpty);
      expect(config.toRtcConfiguration()['iceServers'], isEmpty);
    });

    test('turn requires credentials', () {
      expect(
          () => const IceConfig(servers: <IceServer>[
                IceServer(urls: <String>['turn:turn.example.org:3478'])
              ]).validate(),
          invalid());
      const IceConfig(servers: <IceServer>[
        IceServer(
            urls: <String>['turn:turn.example.org:3478'],
            username: 'u',
            credential: 'c')
      ]).validate();
    });

    test('rejects malformed urls and relay policy without turn', () {
      expect(
          () => const IceConfig(servers: <IceServer>[
                IceServer(urls: <String>['http://nope'])
              ]).validate(),
          invalid());
      expect(
          () => const IceConfig(transportPolicy: IceTransportPolicy.relay)
              .validate(),
          invalid());
    });

    test('public stun preset is valid and opt-in', () {
      IceConfig.publicStun.validate();
      expect(IceConfig.publicStun.servers.single.urls.first, startsWith('stun:'));
    });
  });

  group('Config validation', () {
    test('data limits', () {
      const DataConfig().validate();
      expect(() => const DataConfig(chunkSize: 10).validate(), invalid());
      expect(
          () => const DataConfig(highWaterMark: 10, lowWaterMark: 20).validate(),
          invalid());
      expect(
          () => const DataConfig(maxMessageSize: 100, chunkSize: 1024).validate(),
          invalid());
      expect(
          () => const DataConfig(maxReassemblyBytes: 10).validate(), invalid());
    });

    test('unreliable retransmissions are never zero', () {
      expect(const DataConfig().unreliableMaxRetransmits, 1,
          reason: 'browsers ignore 0 and would make the channel reliable');
      expect(() => const DataConfig(unreliableMaxRetransmits: 0).validate(),
          invalid());
      expect(() => const DataConfig(unreliableMaxRetransmits: 11).validate(),
          invalid());
    });

    test('file transfer limits', () {
      expect(() => const DataConfig(maxFileSize: 0).validate(), invalid());
      expect(() => const DataConfig(fileWindowBytes: 1024).validate(), invalid());
      expect(() => const DataConfig(maxActiveTransfers: 0).validate(), invalid());
      expect(
          () => const DataConfig(fileStallTimeout: Duration.zero).validate(),
          invalid());
    });

    test('video limits', () {
      const VideoConfig().validate();
      expect(() => const VideoConfig(frameRate: 0).validate(), invalid());
      expect(() => const VideoConfig(width: 1).validate(), invalid());
      expect(() => const VideoConfig(maxBitrateKbps: 1).validate(), invalid());
    });

    test('video constraints map', () {
      final map = const VideoConfig(width: 1280, height: 720, frameRate: 30)
          .toConstraints();
      expect(map['width'], 1280);
      expect(map['height'], 720);
      expect(map['frameRate'], 30);
      expect(map['facingMode'], 'user');
      expect(map.containsKey('mandatory'), isFalse,
          reason: 'plain numbers work on every platform, including browsers');
      expect(const VideoConfig(deviceId: 'cam-1').toConstraints()['deviceId'],
          'cam-1');
    });

    test('room options', () {
      const RoomOptions().validate();
      expect(() => const RoomOptions(maxParticipants: 1).validate(), invalid());
      expect(() => const RoomOptions(maxParticipants: 33).validate(), invalid());
      expect(() => const RoomOptions(password: '123').validate(), invalid());
    });

    test('p2p config', () {
      final manual = ManualSignalingAdapter();
      P2PConfig(signaling: manual).validate();
      expect(
          () => P2PConfig(
                  signaling: manual, joinTimeout: const Duration(seconds: 1))
              .validate(),
          invalid());
      expect(
          () => P2PConfig(
                  signaling: manual,
                  heartbeatInterval: const Duration(seconds: 5),
                  heartbeatTimeout: const Duration(seconds: 6))
              .validate(),
          invalid());
      expect(() => P2PConfig(signaling: manual, eventBufferSize: 1).validate(),
          invalid());
    });
  });

  group('Invitation', () {
    test('round trips every field', () {
      const invitation = Invitation(
        roomId: 'ROOM-123',
        hostId: 'HOST',
        token: 'abc_DEF-123',
        hints: <String, dynamic>{
          'lan': <String, dynamic>{
            'a': <String>['192.168.1.5'],
            'p': 4000
          }
        },
      );
      final parsed = Invitation.parse(invitation.encode());
      expect(parsed.roomId, 'ROOM-123');
      expect(parsed.hostId, 'HOST');
      expect(parsed.token, 'abc_DEF-123');
      expect(parsed.requiresPassword, isFalse);
      expect((parsed.hints['lan'] as Map<String, dynamic>)['p'], 4000);
    });

    test('password invitations carry no secret', () {
      const invitation =
          Invitation(roomId: 'R-1234', hostId: 'H', requiresPassword: true);
      final parsed = Invitation.parse(invitation.encode());
      expect(parsed.token, isNull);
      expect(parsed.requiresPassword, isTrue);
    });

    test('rejects garbage', () {
      expect(() => Invitation.parse('hello'), invalid());
      expect(() => Invitation.parse('p2pr1.@@@'), invalid());
      expect(() => Invitation.parse('p2pr1.e30'), invalid());
    });
  });

  group('EventHub', () {
    test('delivers to every listener independently', () async {
      final hub = EventHub<int>(maxBuffered: 10);
      final a = <int>[];
      final b = <int>[];
      hub.stream.listen(a.add);
      hub.add(1);
      hub.stream.listen(b.add);
      hub.add(2);
      await Future<void>.delayed(Duration.zero);
      expect(a, <int>[1, 2]);
      expect(b, <int>[2]);
    });

    test('replays events published before the first listener', () async {
      final hub = EventHub<int>(maxBuffered: 10)..add(1)..add(2);
      final seen = <int>[];
      hub.stream.listen(seen.add);
      hub.add(3);
      await Future<void>.delayed(Duration.zero);
      expect(seen, <int>[1, 2, 3]);
    });

    test('bounds the buffer of a paused listener, dropping the oldest', () async {
      final hub = EventHub<int>(maxBuffered: 3);
      final seen = <int>[];
      final subscription = hub.stream.listen(seen.add);
      subscription.pause();
      for (var i = 1; i <= 10; i++) {
        hub.add(i);
      }
      subscription.resume();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(seen, <int>[8, 9, 10]);
      expect(hub.droppedEvents, 7);
    });

    test('close completes listeners', () async {
      final hub = EventHub<int>(maxBuffered: 3);
      final done = Completer<void>();
      hub.stream.listen((_) {}, onDone: done.complete);
      await hub.close();
      await done.future.timeout(const Duration(seconds: 1));
      hub.add(1);
    });
  });

  test('AsyncLock runs actions strictly in order, even after failures', () async {
    final lock = AsyncLock();
    final order = <int>[];
    final first = lock.run(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      order.add(1);
    });
    final failing = lock.run<void>(() async {
      order.add(2);
      throw StateError('boom');
    });
    final third = lock.run(() async => order.add(3));
    await first;
    await expectLater(failing, throwsStateError);
    await third;
    expect(order, <int>[1, 2, 3]);
  });
}
