import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';

import 'support/cluster.dart';

// These tests drive the real room protocol (admission, authentication, roster,
// host migration, recovery, data routing) over in-memory links. They do not
// exercise WebRTC itself; see example/integration_test for that.

Matcher p2pError(Iterable<P2PErrorCode> codes) => throwsA(predicate(
    (Object e) => e is P2PException && codes.contains(e.code),
    'P2PException with one of $codes'));

bool converged(List<Room> rooms) => rooms.every((Room r) =>
    r.info.participants.length == rooms.length &&
    r.info.participants.every((ParticipantInfo p) =>
        p.connectionState == ParticipantConnectionState.connected));

void main() {
  late Cluster c;

  setUp(() => c = Cluster());
  tearDown(() => c.dispose());

  group('membership', () {
    test('three participants converge on one roster', () async {
      final host = await c.host(options: const RoomOptions(displayName: 'h'));
      final a = await c.join(host, displayName: 'a');
      final b = await c.join(host, displayName: 'b');
      final all = <Room>[host, a, b];
      await eventually(() => converged(all), what: 'full mesh');

      for (final room in all) {
        expect(room.hostId, host.selfId);
        expect(room.state, RoomState.open);
        expect(
            room.info.participants.map((ParticipantInfo p) => p.id).toSet(),
            all.map((Room r) => r.selfId).toSet());
        expect(room.info.participants.where((ParticipantInfo p) => p.isHost),
            hasLength(1));
        expect(room.info.participants.where((ParticipantInfo p) => p.isSelf),
            hasLength(1));
      }
      expect(c.net.between(a.selfId, b.selfId), isNotEmpty,
          reason: 'guests connect to each other directly (full mesh)');
    });

    test('participant ids and join orders are unique', () async {
      final host = await c.host();
      final guests = <Room>[
        await c.join(host),
        await c.join(host),
        await c.join(host),
      ];
      final all = <Room>[host, ...guests];
      await eventually(() => converged(all));
      final ids = all.map((Room r) => r.selfId).toSet();
      expect(ids, hasLength(4));
      final orders = host.info.participants
          .map((ParticipantInfo p) => p.joinOrder)
          .toList();
      expect(orders.toSet(), hasLength(4));
    });

    test('events announce joins and leaves to everybody', () async {
      final host = await c.host();
      final a = await c.join(host);
      final b = await c.join(host);
      await eventually(() => converged(<Room>[host, a, b]));

      expect(
          c.of(host).all<ParticipantJoined>().map(
              (ParticipantJoined e) => e.participant.id),
          containsAll(<String>[a.selfId, b.selfId]));

      await b.leave();
      final leftOnHost = await c.of(host).next<ParticipantLeft>(
          (ParticipantLeft e) => e.participant.id == b.selfId);
      final leftOnA = await c.of(a).next<ParticipantLeft>(
          (ParticipantLeft e) => e.participant.id == b.selfId);
      expect(leftOnHost.reason, ParticipantLeaveReason.left);
      expect(leftOnA.reason, ParticipantLeaveReason.left);
      await eventually(() => converged(<Room>[host, a]));
      expect(c.net.between(a.selfId, b.selfId), isEmpty,
          reason: 'no connection to a departed participant stays open');
      expect(b.state, RoomState.closed);
      expect(c.of(b).all<RoomLeft>(), hasLength(1));
    });

    test('a full room refuses further participants', () async {
      final host = await c.host(options: const RoomOptions(maxParticipants: 2));
      await c.join(host);
      await expectLater(
          c.join(host),
          p2pError(<P2PErrorCode>[P2PErrorCode.roomFull, P2PErrorCode.joinDenied]));
      expect(host.info.participants, hasLength(2));
    });

    test('the join policy can deny a participant', () async {
      final seen = <String?>[];
      final host = await c.host(
        options: RoomOptions(joinPolicy: (JoinRequest request) async {
          seen.add(request.displayName);
          return request.displayName != 'intruder';
        }),
      );
      await expectLater(c.join(host, displayName: 'intruder'),
          p2pError(<P2PErrorCode>[P2PErrorCode.joinDenied]));
      final friend = await c.join(host, displayName: 'friend');
      expect(seen, containsAll(<String>['intruder', 'friend']));
      await eventually(() => converged(<Room>[host, friend]));
    });
  });

  group('authentication', () {
    test('a wrong password is refused and the room is untouched', () async {
      final host = await c.host(
          options: const RoomOptions(password: 'correct horse'));
      await expectLater(
          c.join(host, password: 'battery staple'),
          p2pError(<P2PErrorCode>[
            P2PErrorCode.authenticationFailed,
            P2PErrorCode.joinTimeout,
            P2PErrorCode.joinDenied,
          ]));
      expect(host.info.participants, hasLength(1));
      expect(c.of(host).all<ParticipantJoined>(), isEmpty);
    });

    test('the right password is accepted', () async {
      final host = await c.host(
          options: const RoomOptions(password: 'correct horse'));
      final guest = await c.join(host, password: 'correct horse');
      await eventually(() => converged(<Room>[host, guest]));
    });

    test('a wrong invitation token is refused', () async {
      final host = await c.host();
      await expectLater(
          c.join(host, token: 'not-the-token-not-the-token'),
          p2pError(<P2PErrorCode>[
            P2PErrorCode.authenticationFailed,
            P2PErrorCode.joinTimeout,
            P2PErrorCode.joinDenied,
          ]));
      expect(host.info.participants, hasLength(1));
    });

    test('forged and replayed signals change nothing', () async {
      final host = await c.host();
      final guest = await c.join(host);
      await eventually(() => converged(<Room>[host, guest]));
      final before = c.of(host).seen.length;

      c.hub.inject(host.id, 'mallory', host.selfId, <String, dynamic>{
        'v': 1,
        'r': host.id,
        'f': 'mallory',
        't': host.selfId,
        'ts': DateTime.now().millisecondsSinceEpoch,
        'n': 'AAAAAAAAAAAAAAAAAAAAAA',
        'k': 'offer',
        'b': <String, dynamic>{'sdp': 'x', 'join': <String, dynamic>{'name': 'm'}},
        'm': 'AAAA',
      });
      for (final entry in List.of(c.hub.log)) {
        if (entry.to == host.selfId) {
          c.hub.inject(entry.room, entry.from, entry.to, entry.signal);
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));

      expect(host.info.participants, hasLength(2));
      expect(
          c.of(host).seen.skip(before).whereType<ParticipantJoined>(), isEmpty);
    });
  });

  group('host management', () {
    test('a leaving host hands over to the longest-standing participant',
        () async {
      final host = await c.host();
      final a = await c.join(host);
      final b = await c.join(host);
      await eventually(() => converged(<Room>[host, a, b]));

      await host.leave();
      await c.of(a).next<HostChanged>((HostChanged e) => e.hostId == a.selfId);
      await c.of(b).next<HostChanged>((HostChanged e) => e.hostId == a.selfId);
      expect(a.isHost, isTrue);
      expect(b.isHost, isFalse);
      expect(b.hostId, a.selfId);
      await eventually(() => converged(<Room>[a, b]));
      expect(
          <Room>[a, b].expand((Room r) => r.info.participants).where(
              (ParticipantInfo p) => p.isHost && p.isSelf),
          hasLength(1),
          reason: 'exactly one host');
    });

    test('a new participant can join through the new host', () async {
      final host = await c.host();
      final a = await c.join(host);
      await eventually(() => converged(<Room>[host, a]));
      await host.leave();
      await c.of(a).next<HostChanged>((HostChanged e) => e.hostId == a.selfId);

      final latecomer = await c.join(a);
      await eventually(() => converged(<Room>[a, latecomer]));
      expect(latecomer.hostId, a.selfId);
    });

    test('a crashed host is replaced after recovery fails', () async {
      final host = await c.host();
      final a = await c.join(host);
      final b = await c.join(host);
      await eventually(() => converged(<Room>[host, a, b]));

      c.crash(host);
      await c.of(a).next<HostChanged>((HostChanged e) => e.hostId == a.selfId,
          timeout: const Duration(seconds: 40));
      await c.of(b).next<HostChanged>((HostChanged e) => e.hostId == a.selfId,
          timeout: const Duration(seconds: 40));
      expect(a.isHost, isTrue);
      await eventually(() => converged(<Room>[a, b]),
          timeout: const Duration(seconds: 40));
      expect(c.of(a).all<ParticipantLeft>().map(
              (ParticipantLeft e) => e.participant.id),
          contains(host.selfId));
    }, timeout: const Timeout(Duration(seconds: 90)));

    test('only the host can close the room', () async {
      final host = await c.host();
      final guest = await c.join(host);
      await expectLater(
          guest.close(), p2pError(<P2PErrorCode>[P2PErrorCode.hostOnly]));
    });

    test('closing ends the room for everybody and frees every resource',
        () async {
      final host = await c.host();
      final a = await c.join(host);
      final b = await c.join(host);
      await eventually(() => converged(<Room>[host, a, b]));

      await host.close();
      for (final guest in <Room>[a, b]) {
        final closed = await c.of(guest).next<RoomClosed>((RoomClosed _) => true);
        expect(closed.closedByHost, isTrue);
        await eventually(() => guest.state == RoomState.closed);
      }
      expect(host.state, RoomState.closed);
      expect(c.net.open, isEmpty, reason: 'every link is closed');
      expect(c.hub.connectedCount, 0, reason: 'every adapter is disconnected');
      await expectLater(host.sendData('late'),
          p2pError(<P2PErrorCode>[P2PErrorCode.disposed]));
    });
  });

  group('recovery', () {
    test('an ICE restart recovers a failed link', () async {
      final host = await c.host();
      final guest = await c.join(host);
      await eventually(() => converged(<Room>[host, guest]));

      c.net.fail(c.link(host, guest));
      await c.of(guest).next<Reconnecting>((Reconnecting _) => true);
      await c.of(guest).next<Reconnected>(
          (Reconnected e) => e.participantId == host.selfId);
      await eventually(() => converged(<Room>[host, guest]));
      expect(c.link(host, guest).iceRestarts + c.link(guest, host).iceRestarts,
          greaterThan(0));

      await host.sendData('after recovery');
      final received = await c.of(guest).next<DataReceived>(
          (DataReceived e) => e.message.data == 'after recovery');
      expect(received.message.senderId, host.selfId);
    });

    test('a broken link is rebuilt with a new peer connection', () async {
      final host = await c.host();
      final guest = await c.join(host);
      await eventually(() => converged(<Room>[host, guest]));
      final linksBefore = c.net.peers.length;

      c.net.breakLink(c.link(host, guest));
      await c.of(guest).next<Reconnected>(
          (Reconnected e) => e.participantId == host.selfId,
          timeout: const Duration(seconds: 30));
      await eventually(() => converged(<Room>[host, guest]),
          timeout: const Duration(seconds: 30));
      expect(c.net.peers.length, greaterThan(linksBefore));
      expect(c.net.open, hasLength(2),
          reason: 'old connections were closed, one pair remains');

      await guest.sendData(<String, dynamic>{'again': true});
      await c.of(host).next<DataReceived>(
          (DataReceived e) => (e.message.data as Map)['again'] == true);
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('silence is detected by the heartbeat', () async {
      final host = await c.host();
      final guest = await c.join(host);
      await eventually(() => converged(<Room>[host, guest]));

      c.net.silence(c.link(host, guest));
      await c.of(host).next<Reconnecting>((Reconnecting _) => true,
          timeout: const Duration(seconds: 15));
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('reconnect() on the answering side makes the offerer restart ICE',
        () async {
      final host = await c.host();
      final guest = await c.join(host);
      await eventually(() => converged(<Room>[host, guest]));
      final before =
          c.link(host, guest).iceRestarts + c.link(guest, host).iceRestarts;

      // The host answers every connection, so it cannot restart ICE itself:
      // it must ask the guest to, over the signaling server.
      await host.reconnect();
      await eventually(
          () =>
              c.link(host, guest).iceRestarts +
                  c.link(guest, host).iceRestarts >
              before,
          what: 'an ICE restart');
      await eventually(() => converged(<Room>[host, guest]));

      await host.sendData('after network change');
      await c.of(guest).next<DataReceived>(
          (DataReceived e) => e.message.data == 'after network change');
    });

    test('a participant rejoining with the same client id replaces its ghost',
        () async {
      final host = await c.host();
      final first = await c.join(host,
          displayName: 'student', metadata: <String, dynamic>{'cid': 'dev-1'});
      await eventually(() => converged(<Room>[host, first]));

      // The device loses its connection and comes back as a new participant
      // before the host gave up on the old one.
      c.crash(first);
      final second = await c.join(host,
          displayName: 'student', metadata: <String, dynamic>{'cid': 'dev-1'});

      final events = c.of(host).seen;
      final leftAt = events.indexWhere((RoomEvent e) =>
          e is ParticipantLeft && e.participant.id == first.selfId);
      final joinedAt = events.indexWhere((RoomEvent e) =>
          e is ParticipantJoined && e.participant.id == second.selfId);
      expect(leftAt, isNonNegative, reason: 'the ghost was removed');
      expect(leftAt, lessThan(joinedAt),
          reason: 'removed on rejoin, not after recovery ran out');
      await eventually(() => converged(<Room>[host, second]));
    });

    test('an unrecoverable participant is removed by the host', () async {
      final host = await c.host();
      final a = await c.join(host);
      final b = await c.join(host);
      await eventually(() => converged(<Room>[host, a, b]));

      c.crash(b);
      final left = await c.of(host).next<ParticipantLeft>(
          (ParticipantLeft e) => e.participant.id == b.selfId,
          timeout: const Duration(seconds: 40));
      expect(left.reason, ParticipantLeaveReason.connectionLost);
      await eventually(() => converged(<Room>[host, a]),
          timeout: const Duration(seconds: 40));
    }, timeout: const Timeout(Duration(seconds: 90)));
  });

  group('data', () {
    late Room host;
    late Room a;
    late Room b;

    setUp(() async {
      host = await c.host();
      a = await c.join(host);
      b = await c.join(host);
      await eventually(() => converged(<Room>[host, a, b]));
    });

    test('JSON reaches every other participant', () async {
      final report = await host.sendData(<String, dynamic>{
        'type': 'custom_event',
        'payload': <int>[1, 2, 3],
      }, topic: 'evt');
      expect(report.complete, isTrue);
      expect(report.deliveredTo, unorderedEquals(<String>[a.selfId, b.selfId]));
      for (final room in <Room>[a, b]) {
        final got = await c.of(room).next<DataReceived>(
            (DataReceived e) => e.message.topic == 'evt');
        expect(got.message.kind, DataKind.json);
        expect(got.message.reliability, DataReliability.reliable);
        expect(got.message.senderId, host.selfId);
        expect(got.message.data, <String, dynamic>{
          'type': 'custom_event',
          'payload': <int>[1, 2, 3],
        });
      }
      expect(c.of(host).all<DataReceived>(), isEmpty,
          reason: 'the sender does not receive its own message');
    });

    test('text keeps unicode intact', () async {
      await a.sendData('héllo wörld ✓', to: b.selfId);
      final got = await c.of(b).next<DataReceived>((DataReceived _) => true);
      expect(got.message.kind, DataKind.text);
      expect(got.message.data, 'héllo wörld ✓');
    });

    test('binary arrives byte for byte', () async {
      final bytes = Uint8List.fromList(List<int>.generate(2000, (int i) => i % 256));
      await b.sendData(bytes, to: host.selfId);
      final got = await c.of(host).next<DataReceived>((DataReceived _) => true);
      expect(got.message.kind, DataKind.binary);
      expect(got.message.data, orderedEquals(bytes));
      expect(got.message.sizeBytes, 2000);
    });

    test('a message addressed to one participant reaches only that one',
        () async {
      await host.sendData('private', to: a.selfId);
      await c.of(a).next<DataReceived>((DataReceived e) => e.message.data == 'private');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(c.of(b).all<DataReceived>(), isEmpty);
    });

    test('reliable messages keep their order', () async {
      await Future.wait<SendReport>(<Future<SendReport>>[
        for (var i = 0; i < 100; i++) host.sendData(i, topic: 'seq'),
      ]);
      await eventually(
          () => c.of(a).all<DataReceived>((DataReceived e) => e.message.topic == 'seq').length == 100);
      final numbers = c
          .of(a)
          .all<DataReceived>((DataReceived e) => e.message.topic == 'seq')
          .map((DataReceived e) => e.message.data as int)
          .toList();
      expect(numbers, List<int>.generate(100, (int i) => i));
    });

    test('unreliable messages report drops when the channel is congested',
        () async {
      c.net.dropUnreliable = true;
      final report = await host.sendData(<String, dynamic>{'x': 1},
          reliability: DataReliability.unreliable);
      expect(report.dropped, unorderedEquals(<String>[a.selfId, b.selfId]));
      expect(report.complete, isFalse);

      c.net.dropUnreliable = false;
      final ok = await host.sendData(<String, dynamic>{'x': 2},
          reliability: DataReliability.unreliable);
      expect(ok.complete, isTrue);
      final got = await c.of(a).next<DataReceived>((DataReceived _) => true);
      expect(got.message.reliability, DataReliability.unreliable);
    });

    test('oversized and invalid sends fail with clear errors', () async {
      final tight = await Cluster().host(
          data: const DataConfig(maxMessageSize: 20000));
      await expectLater(tight.sendData(Uint8List(30000)),
          p2pError(<P2PErrorCode>[P2PErrorCode.messageTooLarge]));
      await expectLater(
          host.sendData(Uint8List(20 * 1024),
              reliability: DataReliability.unreliable),
          p2pError(<P2PErrorCode>[P2PErrorCode.messageTooLarge]));
      await expectLater(host.sendData('x', to: 'nobody'),
          p2pError(<P2PErrorCode>[P2PErrorCode.invalidConfiguration]));
      await expectLater(host.sendData('x', topic: 'p2p.mine'),
          p2pError(<P2PErrorCode>[P2PErrorCode.invalidConfiguration]));
      await expectLater(host.sendData(Object()),
          p2pError(<P2PErrorCode>[P2PErrorCode.invalidConfiguration]));
      await tight.leave();
    });
  });

  test('leaving releases every connection and signaling endpoint', () async {
    final host = await c.host();
    final a = await c.join(host);
    await eventually(() => converged(<Room>[host, a]));
    await a.leave();
    await host.leave();
    expect(c.net.open, isEmpty);
    expect(c.hub.connectedCount, 0);
    expect(host.state, RoomState.closed);
    expect(a.state, RoomState.closed);
  });
}
