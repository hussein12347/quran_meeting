import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/maglis/maglis_packet.dart';
import 'package:the_great_quran/maglis/network/maglis_signal.dart';

import 'maglis_simulator.dart';

/// Nobody can speak in the name of somebody else, neither a guest nor somebody
/// outside who knows the code. What the relays let through is tested in
/// maglis_relay_fleet_test.dart.
void main() {
  setUpAll(setUpSimulator);

  group('what is sealed', () {
    final a = MaglisIdentity('12345'), b = MaglisIdentity('12345');
    final c = MaglisIdentity('12345');

    test('is read by the one it is for, and nobody else', () async {
      expect({a.id, b.id, c.id}, hasLength(3));
      final box = (await a.seal(b.id, 'السلام عليكم'))!;
      expect(await b.unseal(a.id, box), 'السلام عليكم');
      expect(await c.unseal(a.id, box), isNull);
      expect(await a.unseal(b.id, box), isNull, reason: 'sent back');
      expect(await b.unseal(c.id, box), isNull, reason: 'under another name');
      expect(latin1.decode(box), isNot(contains('عليكم')));
    });

    test('is another one every time, and cannot be changed', () async {
      final box = (await a.seal(b.id, 'x'))!;
      expect(await a.seal(b.id, 'x'), isNot(box));
      for (int i = 0; i < box.length; i++) {
        final changed = Uint8List.fromList(box)..[i] ^= 1;
        expect(await b.unseal(a.id, changed), isNull, reason: 'byte $i');
        expect(await b.unseal(a.id, box.sublist(0, i)), isNull);
      }
    });

    test('for nobody goes nowhere', () async {
      // The last two are no points of the curve.
      for (final id in ['', 'x', a.id.toUpperCase(), 'f' * 64, '0' * 64]) {
        expect(await b.seal(id, 'x'), isNull, reason: id);
        expect(await b.unseal(id, Uint8List(60)), isNull, reason: id);
      }
      expect(await a.seal(a.id, 'x'), isNull, reason: 'to ourselves');
    });

    test('still opens after many strangers have written', () async {
      final box = (await a.seal(b.id, 'x'))!;
      for (int i = 0; i < 70; i++) {
        await b.unseal('${i + 10}'.padLeft(64, '0'), Uint8List(60));
      }
      expect(await b.unseal(a.id, box), 'x');
    });

    test('arrives in the order it was sent, from the very first', () async {
      final d = MaglisIdentity('12345'), e = MaglisIdentity('12345');
      final arrived = <String?>[];
      await Future.wait([
        for (int i = 0; i < 20; i++)
          d
              .seal(e.id, '$i')
              .then((box) => e.unseal(d.id, box!))
              .then(arrived.add),
      ]);
      expect(arrived, [for (int i = 0; i < 20; i++) '$i']);
    });
  });

  group('a guest', () {
    MaglisPacket act(String name, MaglisHostActionKind kind) => MaglisPacket(
      type: MaglisPacketType.ext,
      senderId: name,
      ts: MaglisController.now() + 1000,
      extType: MaglisExtType.hostAction,
      hostAction: MaglisHostAction(kind: kind),
    );

    void sayRaw(Phone from, List<int> bytes) {
      for (final pc in from.connections.where((pc) => pc.isUsable)) {
        unawaited(
          pc.channel!.send(
            RTCDataChannelMessage.fromBinary(Uint8List.fromList(bytes)),
          ),
        );
      }
    }

    test('cannot act as the host, whatever name they write', () {
      simulate((room) {
        final [a, b, c] = room.join(3, host: 'a');
        for (final kind in [
          MaglisHostActionKind.muteAll,
          MaglisHostActionKind.endForAll,
        ]) {
          final packet = act('a', kind).pack();
          sayRaw(b, packet);
          // The way older apps passed on what somebody else said.
          sayRaw(b, [packet[0] | 0x08, 1, 'a'.codeUnitAt(0), ...packet.skip(1)]);
          // As if they only passed it on.
          unawaited(
            b.signaling
                .seal(
                  MaglisSignal(
                    type: 'packet',
                    senderId: 'a',
                    targetId: 'c',
                    data: {'p': base64Encode(packet)},
                  ),
                )
                .then((box) {
                  sayRaw(
                    b,
                    MaglisPacket(
                      type: MaglisPacketType.sealed,
                      senderId: 'b',
                      sealed: (from: 'a', to: 'c', box: box!),
                    ).pack(),
                  );
                }),
          );
        }
        room.settle(1000);
        expect(c.maglis.inSession && a.maglis.inSession, isTrue);
        expect(c.maglis.isMicMuted, isFalse);
        a.maglis.muteAllParticipants();
        room.settle();
        expect(c.maglis.isMicMuted, isTrue, reason: 'the host still can');
      });
    });

    test('cannot make somebody else leave, or recite', () {
      simulate((room) {
        final [a, b, c] = room.join(3, host: 'a');
        sayRaw(b, [
          ...const MaglisPacket(
            type: MaglisPacketType.leave,
            senderId: 'a',
          ).pack(),
        ]);
        sayRaw(
          c,
          MaglisPacket(
            type: MaglisPacketType.floorClaim,
            senderId: 'a',
            ts: MaglisController.now(),
            cursor: (surah: 2, ayah: 1, word: null),
          ).pack(),
        );
        room.settle(500);
        expect([a.left, c.left], [
          ['b'],
          ['b'],
        ], reason: 'only they themselves are gone');
        expect(a.session.activeReciterId, 'c');
      });
    });

    test('does not become the host while the host has no connection', () {
      simulate((room) {
        final [a, b, c] = room.join(3, host: 'a');
        room.cut(a, c);
        room.settle(10000);
        expect(c.net.isPeerConnected('a'), isFalse);
        b.net.sendPacket(
          MaglisPacket(
            type: MaglisPacketType.ext,
            senderId: 'b',
            ts: MaglisController.now(),
            extType: MaglisExtType.peerMeta,
            peerMeta: const MaglisPeerMeta(isHost: true),
          ),
        );
        room.settle();
        b.net.sendPacket(act('b', MaglisHostActionKind.endForAll));
        room.settle(1000);
        expect(c.maglis.inSession, isTrue);
        expect(c.session.hostId, 'a');
      });
    });

    test('passes on what the host says, without a relay', () {
      simulate((room) {
        final [a, b, c] = room.join(3, host: 'a');
        for (final phone in [a, b, c]) {
          phone.signaling.cutAll();
        }
        room.cut(a, c);
        // Lost with the connection, which nobody has noticed yet.
        a.maglis.toggleHandRaise();
        room.settle(20000);
        expect(c.net.isPeerConnected('a'), isFalse);
        expect(c.session.peerMetas['a']!.handRaised, isTrue);
        a.maglis.muteAllParticipants();
        room.settle();
        expect(c.maglis.isMutedByHost, isTrue);
        expect(b.maglis.isMutedByHost, isTrue);
      });
    });
  });

  group('somebody outside with the ID of a guest', () {
    test('is never heard, and hears nobody', () {
      for (int seed = 1; seed <= 20; seed++) {
        simulate(seed: seed, (room) {
          final [a, b] = room.join(2, host: 'a');
          if (seed.isEven) a.maglis.setAskBeforeJoin(true);
          room
            ..settle(3000)
            ..minDelay = 20
            ..maxDelay = 250;
          final copy = Phone(room, 'b')..signaling.isCopy = true;
          room.phones['copy'] = copy;
          unawaited(copy.net.start());
          for (int i = 0; i < 120; i++) {
            room.settle(500);
            for (final phone in [a, copy]) {
              expect(
                phone.connections.any(
                  (pc) => pc.isUp && pc.other?.phone != (phone == a ? b : null),
                ),
                isFalse,
                reason: 'seed $seed',
              );
            }
          }
          expect([a.linked, b.linked], [1, 1], reason: 'undisturbed');
          room.phones.remove('copy');
          unawaited(copy.net.dispose());
        });
      }
    });

    test('does not keep somebody who is gone in the room', () {
      simulate((room) {
        final [a, b] = room.join(2);
        b.goOffline();
        for (int i = 0; i < 15 && a.left.isEmpty; i++) {
          room.signalTo('a', from: 'b', type: 'beacon');
          room.settle(4000);
        }
        expect(a.left, ['b']);
      });
    });
  });
}
