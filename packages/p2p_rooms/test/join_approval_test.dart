import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';

import 'support/cluster.dart';

// Protocol-level tests over in-memory links (not real WebRTC).
void main() {
  late Cluster c;
  setUp(() => c = Cluster());
  tearDown(() => c.dispose());

  test('host approval lets the guest in', () async {
    final host = await c.host(
        options: const RoomOptions(requireApproval: true));
    final joining = c.join(host, displayName: 'guest');
    final request = await c.of(host).next<JoinRequested>((_) => true);
    expect(request.displayName, 'guest');
    expect(host.info.participants, hasLength(1));
    await request.approve();
    final guest = await joining;
    await eventually(() => host.info.participants.length == 2,
        what: 'guest admitted');
    expect(guest.hostId, host.selfId);
  });

  test('host denial rejects the guest', () async {
    final host = await c.host(
        options: const RoomOptions(requireApproval: true));
    final joining = c.join(host, displayName: 'guest');
    final expectation = expectLater(
        joining,
        throwsA(isA<P2PException>()
            .having((P2PException e) => e.code, 'code', P2PErrorCode.joinDenied)));
    final request = await c.of(host).next<JoinRequested>((_) => true);
    await request.deny();
    await expectation;
    expect(host.info.participants, hasLength(1));
  });

  test('without approval nobody is asked', () async {
    final host = await c.host();
    await c.join(host);
    expect(c.of(host).all<JoinRequested>(), isEmpty);
  });
}
