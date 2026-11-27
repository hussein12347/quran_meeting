import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';

Matcher p2pError(P2PErrorCode code) => throwsA(
    predicate((Object e) => e is P2PException && e.code == code));

void main() {
  late ManualSignalingAdapter adapter;
  late P2PRooms p2p;

  setUp(() async {
    adapter = ManualSignalingAdapter();
    p2p = P2PRooms();
    await p2p.initialize(config: P2PConfig(signaling: adapter));
  });

  tearDown(() => p2p.dispose());

  test('operations before initialize fail clearly', () async {
    await expectLater(P2PRooms().createRoom(),
        p2pError(P2PErrorCode.notInitialized));
  });

  test('initialize validates the configuration', () async {
    await expectLater(
        P2PRooms().initialize(
            config: P2PConfig(
                signaling: adapter, joinTimeout: const Duration(seconds: 1))),
        p2pError(P2PErrorCode.invalidConfiguration));
  });

  test('createRoom produces a coherent room and RoomCreated event', () async {
    final room = await p2p.createRoom(
      options: const RoomOptions(
          maxParticipants: 4,
          displayName: 'Host',
          metadata: <String, dynamic>{'role': 'teacher'}),
    );
    final events = <RoomEvent>[];
    room.events.listen(events.add);
    await Future<void>.delayed(Duration.zero);

    expect(events.first, isA<RoomCreated>());
    expect(room.id, matches(RegExp(r'^[0-9A-Z]{4}-[0-9A-Z]{4}-[0-9A-Z]{4}$')));
    expect(room.isHost, isTrue);
    expect(room.hostId, room.selfId);
    expect(room.state, RoomState.open);
    final info = room.info;
    expect(info.maxParticipants, 4);
    expect(info.participants.length, 1);
    expect(info.participants.single.isHost, isTrue);
    expect(info.participants.single.isSelf, isTrue);
    expect(info.participants.single.displayName, 'Host');
    expect(info.participants.single.metadata['role'], 'teacher');
    expect(info.participants.single.connectionState,
        ParticipantConnectionState.connected);
    expect(DateTime.now().difference(info.createdAt).inSeconds, lessThan(5));
    expect(p2p.currentRoom, same(room));
  });

  test('the invitation contains the room, host and a fresh secret', () async {
    final room = await p2p.createRoom();
    final invitation = room.invitation;
    expect(invitation.roomId, room.id);
    expect(invitation.hostId, room.selfId);
    expect(invitation.token, isNotNull);
    expect(invitation.requiresPassword, isFalse);
    final parsed = Invitation.parse(invitation.encode());
    expect(parsed.token, invitation.token);
  });

  test('password rooms never put the password in the invitation', () async {
    final room = await p2p.createRoom(
        options: const RoomOptions(password: 'correct horse'));
    expect(room.invitation.token, isNull);
    expect(room.invitation.requiresPassword, isTrue);
    expect(room.invitation.encode(), isNot(contains('correct')));
  });

  test('a custom room id is normalized and validated', () async {
    final room =
        await p2p.createRoom(options: const RoomOptions(roomId: 'room-123'));
    expect(room.id, 'ROOM-123');
    await room.leave();
    await expectLater(
        p2p.createRoom(options: const RoomOptions(roomId: 'no spaces!')),
        p2pError(P2PErrorCode.invalidConfiguration));
  });

  test('a second room is refused while one is active', () async {
    await p2p.createRoom();
    await expectLater(
        p2p.createRoom(), p2pError(P2PErrorCode.alreadyInRoom));
  });

  test('invalid room options are rejected before anything starts', () async {
    await expectLater(
        p2p.createRoom(options: const RoomOptions(maxParticipants: 1)),
        p2pError(P2PErrorCode.invalidConfiguration));
    expect(p2p.currentRoom, isNull);
  });

  test('leave emits RoomLeft, completes the stream and frees the facade', () async {
    final room = await p2p.createRoom();
    final events = <RoomEvent>[];
    final done = Completer<void>();
    room.events.listen(events.add, onDone: done.complete);
    await room.leave();
    await done.future.timeout(const Duration(seconds: 2));
    expect(events.whereType<RoomLeft>().length, 1);
    expect(room.state, RoomState.closed);
    expect(p2p.currentRoom, isNull);
    await room.leave();
  });

  test('close emits RoomClosed and allows a new room afterwards', () async {
    final room = await p2p.createRoom();
    final events = <RoomEvent>[];
    room.events.listen(events.add);
    await room.close();
    await Future<void>.delayed(Duration.zero);
    expect(events.whereType<RoomClosed>().single.closedByHost, isTrue);
    final next = await p2p.createRoom();
    expect(next.id, isNot(room.id));
  });

  test('sending in a closed room fails', () async {
    final room = await p2p.createRoom();
    await room.leave();
    await expectLater(room.sendData(<String, dynamic>{'a': 1}),
        p2pError(P2PErrorCode.disposed));
  });

  test('payload validation happens before any network activity', () async {
    final room = await p2p.createRoom();
    await expectLater(
        room.sendData(Object()), p2pError(P2PErrorCode.invalidConfiguration));
    await expectLater(
        room.sendData(<String, dynamic>{'big': 'x' * 70000},
            reliability: DataReliability.unreliable),
        p2pError(P2PErrorCode.messageTooLarge));
    await expectLater(room.sendData('x', topic: 'é' * 200),
        p2pError(P2PErrorCode.invalidConfiguration));
    await expectLater(room.sendData('x', to: 'nobody'),
        p2pError(P2PErrorCode.invalidConfiguration));
  });

  test('sending with nobody connected reports an empty delivery', () async {
    final room = await p2p.createRoom();
    final report = await room.sendData(<String, dynamic>{'type': 'ping'});
    expect(report.deliveredTo, isEmpty);
    expect(report.complete, isTrue);
  });

  test('joining needs an invitation and a secret', () async {
    await expectLater(
        p2p.joinRoom(roomId: 'ROOM-123'),
        p2pError(P2PErrorCode.invalidConfiguration));
    await expectLater(
        p2p.joinRoom(), p2pError(P2PErrorCode.invalidConfiguration));
  });

  test('forged or unauthenticated signals never create participants', () async {
    final room = await p2p.createRoom();
    final events = <RoomEvent>[];
    room.events.listen(events.add);
    final forged = ManualSignalingAdapter();
    await forged.connect(const SignalingSession(
        roomId: 'X', selfId: 'mallory', isHost: false));
    await forged.sendSignal(room.selfId, <String, dynamic>{
      'v': 1,
      'r': room.id,
      'f': 'mallory',
      't': room.selfId,
      'ts': DateTime.now().millisecondsSinceEpoch,
      'n': 'nonce',
      'k': 'offer',
      'b': <String, dynamic>{
        'sdp': 'v=0',
        'g': 1,
        'join': <String, dynamic>{'name': 'evil'}
      },
      'm': 'not-a-valid-mac',
    });
    expect(adapter.receive(forged.latestOutgoing!.code), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(room.participants.length, 1);
    expect(events.whereType<ParticipantJoined>(), isEmpty);
  });
}
