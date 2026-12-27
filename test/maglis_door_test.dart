import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/maglis/maglis_packet.dart';

import 'maglis_simulator.dart';

/// Who may come into a room, when knowing its code is not enough.

List<String> atDoorOf(Phone phone) => [
  for (final request in phone.maglis.joinRequests) request.id,
];

/// Everybody of [inside] is linked with each other, and nobody with [outside].
void expectApart(List<Phone> inside, List<Phone> outside) {
  for (final phone in inside) {
    expect(phone.linked, inside.length - 1, reason: phone.id);
    for (final stranger in outside) {
      expect(phone.net.remotePeerIds, isNot(contains(stranger.id)));
    }
  }
  for (final stranger in outside) {
    expect(stranger.connections.where((c) => c.isUsable), isEmpty);
  }
}

void main() {
  setUpAll(setUpSimulator);

  test('without it everyone who knows the code comes in', () {
    simulate((room) {
      final [a, b] = room.join(2, host: 'a');
      expect(a.maglis.asksBeforeJoin, isFalse);
      final c = room.add('c');
      room.settle(5000);
      expect(c.linked, 2);
      expect(atDoorOf(a), isEmpty);
      expect(b.maglis.asksBeforeJoin, isFalse);
    });
  });

  test('a stranger hears and says nothing until they are let in', () {
    simulate((room) {
      final [a, b, c] = room.join(3, host: 'a');
      var asked = 0;
      a.maglis.onJoinRequest = () => asked++;
      a.maglis.setAskBeforeJoin(true);
      room.settle(200);
      expect(b.maglis.asksBeforeJoin && c.maglis.asksBeforeJoin, isTrue);
      final d = room.add('d');
      room.settle(60000);
      expectApart([a, b, c], [d]);
      expect(atDoorOf(a), ['d']);
      expect(asked, 1, reason: 'once, however often they knock');
      expect(atDoorOf(b), isEmpty, reason: 'it is not up to them');
      // Not over signaling either.
      d.record(2, 1);
      room.settle(1000);
      for (final p in [a, b, c]) {
        expect(p.maglis.isRemoteReciting, isFalse);
      }
      d.stop();
      a.maglis.answerJoinRequest('d', isWelcome: true);
      room.settle(20000);
      for (final p in [a, b, c, d]) {
        expect(p.linked, 3);
        expect(p.maglis.asksBeforeJoin, isTrue);
      }
      expect(atDoorOf(a), isEmpty);
    });
  });

  test('one who asks first waits outside, by name', () {
    simulate((room) {
      final [a, b] = room.join(2, host: 'a');
      a.maglis.setAskBeforeJoin(true);
      room.settle(200);
      room.phones['x'] = Phone(room, 'x')..signaling.onSignal = (_) {};
      for (final p in [a, b]) {
        p.signaling.sent.clear();
      }
      void probe() {
        for (final to in ['a', 'b']) {
          room.signalTo(to, from: 'x', type: 'join_probe', data: {'n': 'Umar'});
        }
        room.settle(1000);
      }

      List<String> answers(Phone p) => [
        for (final type in p.signaling.sent)
          if (type.startsWith('join_')) type,
      ];

      probe();
      expect(a.maglis.joinRequests, [(id: 'x', name: 'Umar')]);
      expect(answers(a), ['join_wait']);
      expect(answers(b), isEmpty);
      probe();
      expect(a.maglis.joinRequests, hasLength(1));
      expect(answers(a), ['join_wait', 'join_wait'], reason: 'still waiting');
      a.maglis.answerJoinRequest('x', isWelcome: true);
      room.settle(500);
      expect(answers(a).last, 'join_ack');
      expect(a.net.remotePeerIds, ['b'], reason: 'they come by themselves');
      probe();
      expect(answers(b), ['join_ack'], reason: 'everyone knows');
      room.phones.remove('x');
    });
  });

  test('turned away, or gone', () {
    simulate((room) {
      final [a, _] = room.join(2, host: 'a');
      a.maglis.setAskBeforeJoin(true);
      final d = room.add('d');
      room.settle(1000);
      a.signaling.sent.clear();
      a.maglis.answerJoinRequest('d', isWelcome: false);
      expect(atDoorOf(a), isEmpty);
      expect(a.signaling.sent, ['join_reject']);
      unawaited(d.net.dispose());
      room.phones.remove('d');
      room.signalTo('a', from: 'e', type: 'join_probe');
      room.settle(1000);
      expect(atDoorOf(a), ['e']);
      room.settle(31000);
      expect(atDoorOf(a), isEmpty, reason: 'they stopped asking');
    });
  });

  test('whoever was turned away is not asked about again', () {
    simulate((room) {
      final [a, b] = room.join(2, host: 'a');
      a.maglis.setAskBeforeJoin(true);
      final d = room.add('d');
      room.settle(1000);
      a.maglis.answerJoinRequest('d', isWelcome: false);
      room.settle(60000); // Their app is still in the room, and calls.
      expect(atDoorOf(a), isEmpty);
      expectApart([a, b], [d]);
      a.signaling.sent.clear();
      room.signalTo('a', from: 'd', type: 'join_probe');
      room.settle(1000);
      expect(a.signaling.sent, contains('join_reject'));
      expect(atDoorOf(a), isEmpty);
    });
  });

  test('one who has just come cannot welcome others', () {
    simulate((room) {
      final [a, b] = room.join(2, host: 'a');
      Map<String, dynamic>? welcomeOf(Phone phone, String id) {
        Map<String, dynamic>? data;
        room.phones[id] = Phone(room, id)
          ..signaling.onSignal = (signal) {
            if (signal.type == 'join_ack' && signal.senderId == phone.id) {
              data = signal.data;
            }
          };
        room.signalTo(phone.id, from: id, type: 'join_probe');
        room.settle(1000);
        room.phones.remove(id);
        return data;
      }

      expect(welcomeOf(b, 'x')!['ok'], isNull);
      a.maglis.setAskBeforeJoin(true);
      room.settle(200);
      expect(welcomeOf(b, 'y'), isNull, reason: 'the door is guarded');
      a.maglis.setAskBeforeJoin(false);
      room.settle(200);
      expect(welcomeOf(b, 'z')!['ok'], 1);
    });
  });

  test('no longer asking lets in whoever waits', () {
    simulate((room) {
      final [a, b] = room.join(2, host: 'a');
      a.maglis.setAskBeforeJoin(true);
      final d = room.add('d');
      room.settle(1000);
      expectApart([a, b], [d]);
      a.maglis.setAskBeforeJoin(false);
      room.settle(15000);
      expect(d.linked, 2);
      expect(b.maglis.asksBeforeJoin, isFalse);
    });
  });

  test('whoever was here comes back without asking', () {
    simulate((room) {
      final [a, b, c] = room.join(3, host: 'a');
      a.maglis.setAskBeforeJoin(true);
      room.settle(200);
      c.goOffline();
      room.settle(150000);
      expect(a.net.remotePeerIds, ['b']);
      c.goOnline();
      room.settle(60000);
      expect([a.linked, b.linked, c.linked], [2, 2, 2]);
      expect(atDoorOf(a), isEmpty);
    });
  });

  test('without the host the first of the others decides', () {
    simulate((room) {
      final [a, b, c] = room.join(3, host: 'c');
      c.maglis.setAskBeforeJoin(true);
      room.settle(200);
      expect(a.maglis.decidesWhoJoins, isFalse);
      unawaited(c.net.dispose());
      room.phones.remove('c');
      room.settle(1000);
      expect(a.maglis.decidesWhoJoins, isTrue);
      expect(b.maglis.decidesWhoJoins, isFalse);
      expect(a.maglis.asksBeforeJoin, isTrue);
      final d = room.add('d');
      room.settle(5000);
      expectApart([a, b], [d]);
      a.maglis.answerJoinRequest('d', isWelcome: true);
      room.settle(15000);
      expect(d.linked, 2);
    });
  });

  test('a newcomer with the lowest ID does not open the door', () {
    simulate((room) {
      final b = room.add('b', isHost: true), c = room.add('c');
      room.settle(3000);
      b.maglis.setAskBeforeJoin(true);
      room.settle(200);
      unawaited(b.net.dispose());
      room.phones.remove('b');
      room.settle(1000);
      final a = room.add('a');
      room.settle(1000);
      c.maglis.answerJoinRequest('a', isWelcome: true);
      room.settle(15000);
      expect(a.linked, 1);
      for (final p in [a, c]) {
        expect(p.maglis.asksBeforeJoin, isTrue, reason: p.id);
      }
      final d = room.add('d');
      room.settle(10000);
      expectApart([a, c], [d]);
      expect(atDoorOf(a), ['d']);
    });
  });

  test('whoever is removed leaves everyone, and has to ask to return', () {
    simulate((room) {
      final [a, b, c] = room.join(3, host: 'a');
      var removed = 0;
      c.maglis.onRemoved = () => removed++;
      b.maglis.removeParticipant('c'); // Not theirs to do.
      room.settle(1000);
      expect(c.linked, 2);
      a.maglis.removeParticipant('c');
      room.settle(2000);
      expect(removed, 1);
      expect(c.maglis.inSession, isFalse);
      expectApart([a, b], [c]);
      expect(b.maglis.participants, hasLength(2));
      // The same app again, or a new one with the same code.
      room.signalTo('a', from: 'c', type: 'beacon');
      room.signalTo('b', from: 'c', type: 'beacon');
      room.phones.remove('c');
      final d = room.add('d');
      room.settle(5000);
      expectApart([a, b], [d]);
      expect(atDoorOf(a), ['d']);
    });
  });

  test('an older app that is removed is left alone by everyone', () {
    simulate((room) {
      final [a, b, c] = room.join(3, host: 'a');
      c.obeysHost = false;
      a.maglis.removeParticipant('c');
      room.settle(60000);
      expectApart([a, b], [c]);
      expect(atDoorOf(a), isEmpty);
    });
  });

  test('nobody can make themselves the host while one is here', () {
    simulate((room) {
      final [a, b, c] = room.join(3, host: 'a');
      MaglisPacket of(Phone from, MaglisExtType type, Object body) =>
          MaglisPacket(
            type: MaglisPacketType.ext,
            senderId: from.id,
            ts: MaglisController.now(),
            extType: type,
            peerMeta: body is MaglisPeerMeta ? body : null,
            hostAction: body is MaglisHostAction ? body : null,
          );
      b.net.sendPacket(
        of(
          b,
          MaglisExtType.peerMeta,
          const MaglisPeerMeta(
            isHost: true,
            gate: MaglisGate(isGuarded: true, removed: {'a'}, revision: 99),
          ),
        ),
      );
      room.settle();
      for (final kind in [
        MaglisHostActionKind.muteAll,
        MaglisHostActionKind.endForAll,
      ]) {
        b.net.sendPacket(
          of(b, MaglisExtType.hostAction, MaglisHostAction(kind: kind)),
        );
      }
      room.settle(1000);
      expect(c.maglis.inSession && a.maglis.inSession, isTrue);
      expect(c.maglis.isMicMuted, isFalse);
      expect([a.linked, c.linked], [2, 2]);
    });
  });

  test('what the others are told of it', () {
    const gate = MaglisGate(
      isGuarded: true,
      admitted: {'a', 'b'},
      removed: {'c'},
      revision: 3,
    );
    MaglisPeerMeta read(Object? json) =>
        MaglisPeerMeta.fromJson(jsonDecode(jsonEncode(json)));
    final back = read(const MaglisPeerMeta(gate: gate).toJson()).gate!;
    expect(back.toJson(), gate.toJson());
    expect(
      [for (final id in 'abcd'.split('')) back.lets(id)],
      [true, true, false, false],
    );
    expect(read({'n': 'old app'}).gate, isNull);
    for (final nonsense in [
      5,
      [],
      {
        'l': 'x',
        'a': 7,
        'x': [1, null],
        'r': 'z',
      },
    ]) {
      expect(read({'g': nonsense}).gate?.lets('a') ?? true, isTrue);
    }
  });
}
