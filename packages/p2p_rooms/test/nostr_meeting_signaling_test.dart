import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';

final class _InMemorySignalingAdapter implements SignalingAdapter {
  _InMemorySignalingAdapter(this.selfId, this._hub) {
    _hub[selfId] = this;
  }

  final String selfId;
  final Map<String, _InMemorySignalingAdapter> _hub;
  final StreamController<SignalingMessage> _messages =
      StreamController<SignalingMessage>.broadcast();

  bool connected = false;
  bool disconnected = false;

  @override
  SignalingCapabilities get capabilities => const SignalingCapabilities(
        canReachAnyPeer: true,
        supportsBroadcast: true,
        supportsTrickleIce: true,
      );

  @override
  Map<String, dynamic> get invitationHints => const <String, dynamic>{};

  @override
  Stream<SignalingMessage> get messages => _messages.stream;

  @override
  Future<void> connect(SignalingSession session) async {
    connected = true;
  }

  @override
  Future<void> sendSignal(String targetId, Map<String, dynamic> signal) async {
    if (targetId == SignalingAdapter.broadcastTarget) {
      for (final entry in _hub.entries) {
        if (entry.key != selfId) {
          entry.value._messages
              .add(SignalingMessage(senderId: selfId, signal: signal));
        }
      }
      return;
    }
    _hub[targetId]
        ?._messages
        .add(SignalingMessage(senderId: selfId, signal: signal));
  }

  @override
  Future<void> disconnect() async {
    disconnected = true;
    await _messages.close();
  }
}

void main() {
  test('NostrMeetingSignaling bridges v2 envelopes over SignalingAdapter',
      () async {
    final hub = <String, _InMemorySignalingAdapter>{};
    final hostAdapter = _InMemorySignalingAdapter('host-1', hub);
    final guestAdapter = _InMemorySignalingAdapter('guest-1', hub);

    final hostSig = NostrMeetingSignaling(adapter: hostAdapter, isHost: true);
    final guestSig =
        NostrMeetingSignaling(adapter: guestAdapter, isHost: false);

    final hostSeen = <SignalingEnvelope>[];
    final guestSeen = <SignalingEnvelope>[];
    final sub1 = hostSig.envelopes.listen(hostSeen.add);
    final sub2 = guestSig.envelopes.listen(guestSeen.add);

    await hostSig.connect(
      roomCode: 'MZXW6YTBOI======',
      localParticipantId: 'host-1',
      joinToken: debugNoOpJoinToken,
      displayName: 'Teacher',
    );
    await guestSig.connect(
      roomCode: 'MZXW6YTBOI======',
      localParticipantId: 'guest-1',
      joinToken: debugNoOpJoinToken,
      displayName: 'Student',
    );

    await Future<void>.delayed(Duration.zero);

    expect(hostSeen.whereType<JoinEnvelope>().map((e) => e.from),
        contains('guest-1'));
    expect(guestSeen.whereType<JoinEnvelope>().map((e) => e.from),
        contains('host-1'));

    await guestSig.send(
      const OfferEnvelope(
        room: 'MZXW6YTBOI======',
        from: 'guest-1',
        to: 'host-1',
        seq: 10,
        ts: 1700000000000,
        data: <String, dynamic>{'sdp': 'v=0...'},
      ),
    );
    await Future<void>.delayed(Duration.zero);

    final offers = hostSeen.whereType<OfferEnvelope>().toList();
    expect(offers, hasLength(1));
    expect(offers.single.sdp, 'v=0...');

    await hostSig.disconnect();
    await guestSig.disconnect();
    expect(hostAdapter.disconnected, isTrue);
    expect(guestAdapter.disconnected, isTrue);
    await sub1.cancel();
    await sub2.cancel();
  });
}

