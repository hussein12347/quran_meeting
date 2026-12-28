import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/maglis/maglis_packet.dart';

import 'maglis_simulator.dart';

/// Who came and left, what the host did, and who has the Mushaf open.

/// What the app of [phone] tells its user, oldest first.
List<String> newsOf(Phone phone) {
  final news = <String>[];
  phone.maglis
    ..onPersonJoined = ((name) => news.add('+$name'))
    ..onPersonLeft = ((name) => news.add('-$name'))
    ..onEndedByHost = (() => news.add('ended'))
    ..onMutedByHost = (() => news.add('muted'));
  return news;
}

void leave(Room room, Phone phone) {
  unawaited(phone.net.dispose());
  room.phones.remove(phone.id);
  room.settle(1000);
}

MaglisPacket action(Phone from, MaglisHostAction action) => MaglisPacket(
  type: MaglisPacketType.ext,
  senderId: from.id,
  ts: MaglisController.now(),
  extType: MaglisExtType.hostAction,
  hostAction: action,
);

void main() {
  setUpAll(setUpSimulator);

  group('who came and left', () {
    test('is told once, by name', () {
      simulate((room) {
        final [a, _] = room.join(2);
        final news = newsOf(a);
        final c = room.add('c')..maglis.setLocalDisplayName('Umar');
        room.settle(5000);
        expect(news, ['+Umar']);
        c.maglis
          ..setLocalDisplayName('Umar Ali')
          ..toggleHandRaise();
        room.settle(5000);
        expect(news, ['+Umar']);
        leave(room, c);
        expect(news, ['+Umar', '-Umar Ali']);
      });
    });

    test('is told without a name after two seconds', () {
      simulate((room) {
        final a = room.add('a');
        final news = newsOf(a);
        room.settle(1000);
        final b = room.add('b');
        room.settle(1500);
        expect(a.joined, 1);
        expect(news, isEmpty, reason: 'they may still say it');
        room.settle(1000);
        expect(news, ['+']);
        b.maglis.setLocalDisplayName('Umar');
        room.settle(1000);
        expect(news, ['+']);
        leave(room, b);
        expect(news, ['+', '-Umar']);
      });
    });

    test('by the name they gave when they asked to join', () {
      simulate((room) {
        final a = room.add('a');
        final news = newsOf(a);
        room.settle(1000);
        room.phones['b'] = Phone(room, 'b')..signaling.onSignal = (_) {};
        room.signalTo('a', from: 'b', type: 'join_probe', data: {'n': ' Umar '});
        room.settle(5000);
        expect(news, isEmpty, reason: 'they only asked');
        room.phones.remove('b');
        room.add('b');
        room.settle(100);
        expect(news, ['+Umar'], reason: 'before they are connected');
      });
    });

    test('is told of those we found here only when they leave', () {
      simulate((room) {
        final [_, b] = room.join(2);
        b.maglis.setLocalDisplayName('Umar');
        final c = room.add('c');
        c.session.joinedTs = MaglisController.now();
        final news = newsOf(c);
        room.settle(20000);
        expect(c.linked, 2);
        expect(news, isEmpty);
        final d = room.add('d')..maglis.setLocalDisplayName('Ali');
        room.settle(5000);
        expect(news, ['+Ali'], reason: 'and only of the new one');
        leave(room, b);
        expect(news, ['+Ali', '-Umar']);
        leave(room, d);
        expect(news, ['+Ali', '-Umar', '-Ali']);
      });
    });

    test('is not told of a short cut, and of both ends of a long one', () {
      simulate((room) {
        final a = room.add('a');
        final news = newsOf(a);
        final b = room.add('b')..maglis.setLocalDisplayName('Umar');
        room.settle(5000);
        expect(news, ['+Umar']);
        b.goOffline();
        room.settle(25000);
        b.goOnline();
        room.settle(30000);
        expect(a.linked, 1);
        expect(news, ['+Umar']);
        b.goOffline();
        room.settle(150000);
        expect(news, ['+Umar', '-Umar']);
        b.goOnline();
        room.settle(30000);
        expect(news, ['+Umar', '-Umar', '+Umar']);
      });
    });

    test('hears within half a minute that an app died', () {
      simulate((room) {
        final a = room.add('a');
        final b = room.add('b');
        room.settle(5000);
        b.goOffline();
        room.settle(20000);
        expect(a.net.participantCount, 2, reason: 'it may only be a tunnel');
        room.settle(10000);
        expect(a.net.participantCount, 1);
      });
    });

    test('keeps somebody longer whom another one still reaches', () {
      simulate((room) {
        final [a, b, c] = room.join(3);
        room.cut(a, b);
        room.settle(120000);
        expect(a.net.participantCount, 3);
        expect(c.net.participantCount, 3);
      });
    });

    test('is not told of somebody who was gone before that', () {
      simulate((room) {
        final a = room.add('a');
        final news = newsOf(a);
        room.settle(1000);
        final b = room.add('b');
        room.settle(500);
        expect(a.joined, 1);
        leave(room, b);
        room.settle(5000);
        expect(a.left, ['b']);
        expect(news, isEmpty);
      });
    });

    test('is not told to the host who sent them out', () {
      simulate((room) {
        final a = room.add('a', isHost: true), b = room.add('b');
        final news = newsOf(a), others = newsOf(b);
        room.settle(3000);
        room.add('c').maglis.setLocalDisplayName('Umar');
        room.settle(5000);
        news.clear();
        others.clear();
        a.maglis.removeParticipant('c');
        room.settle(3000);
        expect(a.net.remotePeerIds, ['b']);
        expect(news, isEmpty);
        expect(others, ['-Umar']);
      });
    });
  });

  group('the host', () {
    test('ends the meeting for everyone, who hear why', () {
      simulate((room) {
        final phones = room.join(3, host: 'a');
        final news = [for (final phone in phones) newsOf(phone)];
        for (final phone in phones) {
          phone.maglis.setLocalDisplayName(phone.id);
        }
        bool? wasInside;
        final tell = phones[1].maglis.onEndedByHost!;
        phones[1].maglis.onEndedByHost = () {
          wasInside = phones[1].maglis.inSession && !phones[1].maglis.isLeaving;
          tell();
        };
        room.settle(1000);
        unawaited(phones[0].maglis.endMeetingForAll());
        room.settle(5000);
        expect(news, [
          [],
          ['ended'],
          ['ended'],
        ]);
        expect(wasInside, isTrue, reason: 'before leaving');
        expect(phones.any((phone) => phone.maglis.inSession), isFalse);
      });
    });

    test('is the only one who can do any of it', () {
      simulate((room) {
        final [a, b, c] = room.join(3, host: 'a');
        final news = [newsOf(a), newsOf(c)];
        b.maglis
          ..muteAllParticipants()
          ..muteParticipant('c');
        for (final kind in MaglisHostActionKind.values) {
          b.net.sendPacket(action(b, MaglisHostAction(kind: kind, target: 'c')));
          room.settle(5);
        }
        room.settle(2000);
        expect(news, [[], []]);
        for (final phone in [a, c]) {
          expect(phone.maglis.inSession, isTrue);
          expect(phone.maglis.isMicMuted, isFalse);
        }
      });
    });

    test('mutes only the one who is meant, and only once', () {
      simulate((room) {
        final [a, b, c] = room.join(3, host: 'a');
        final news = [newsOf(b), newsOf(c)];
        a.maglis.muteParticipant('b');
        room.settle(1000);
        expect(b.maglis.isMicMuted && b.maglis.isMutedByHost, isTrue);
        expect(c.maglis.isMicMuted || c.maglis.isMutedByHost, isFalse);
        expect(news, [
          ['muted'],
          [],
        ]);
        a.maglis.muteAllParticipants();
        room.settle(1000);
        expect(news, [
          ['muted'],
          ['muted'],
        ], reason: 'the first one was muted already');
        b.maglis.setMicMuted(false);
        a.maglis.muteParticipant('nobody');
        room.settle(1000);
        expect(b.maglis.isMicMuted, isFalse);
      });
    });

    test('mutes somebody who recites after it, and then says so', () {
      simulate((room) {
        final [a, b] = room.join(2, host: 'a');
        final news = newsOf(b);
        b.record(2, 1);
        a.maglis
          ..muteParticipant('b')
          ..muteAllParticipants();
        room.settle(1000);
        expect(b.maglis.isMicMuted, isFalse);
        expect(news, isEmpty);
        b.stop();
        expect(b.maglis.isMicMuted, isTrue);
        expect(news, ['muted']);
      });
    });

    test('is no news to a reciter who was muted before', () {
      simulate((room) {
        final [a, b] = room.join(2, host: 'a');
        final news = newsOf(b);
        b.maglis.setMicMuted(true);
        b.record(2, 1);
        a.maglis.muteAllParticipants();
        room.settle(1000);
        b.stop();
        expect(b.maglis.isMicMuted, isTrue);
        // Nor to one who has since turned it off and on.
        b.maglis.setMicMuted(false);
        b.record(2, 1);
        a.maglis.muteAllParticipants();
        room.settle(1000);
        b.maglis
          ..setMicMuted(true)
          ..setMicMuted(false);
        b.stop();
        expect(b.maglis.isMicMuted, isFalse);
        expect(news, isEmpty);
      });
    });

    test('an older app takes muting one for turning no page', () {
      simulate((room) {
        final [a, b] = room.join(2, host: 'a');
        final news = newsOf(b), pages = <int>[];
        b.maglis.onSyncMushafUI = (page, _, _) => pages.add(page);
        const mute = MaglisHostAction(
          kind: MaglisHostActionKind.muteOne,
          target: 'b',
        );
        final json = jsonDecode(jsonEncode(mute.toJson())) as Map;
        expect(json['k'], 3);
        // It knows three kinds, and takes any higher one for the last.
        const known = [
          MaglisHostActionKind.muteAll,
          MaglisHostActionKind.endForAll,
          MaglisHostActionKind.syncPage,
        ];
        final read = MaglisHostAction(
          kind: known[(json['k'] as int).clamp(0, known.length - 1)],
          page: json['p'] as int?,
          surah: json['s'] as int?,
          ayah: json['a'] as int?,
        );
        expect(read.kind, MaglisHostActionKind.syncPage);
        b.maglis.handlePacketForTesting(action(a, read));
        room.settle(1000);
        expect(pages, isEmpty);
        expect(news, isEmpty);
        expect(b.maglis.isMicMuted, isFalse);
        expect(b.maglis.inSession, isTrue);
      });
    });
  });

  group('the open Mushaf', () {
    int? pageOf(Phone phone, String id) => phone.maglis.participants
        .firstWhere((person) => person.id == id)
        .mushafPage;

    test('is known to everyone, and to who comes later', () {
      simulate((room) {
        final [a, b] = room.join(2);
        expect(pageOf(b, 'a'), isNull);
        a.maglis.setMushafPage(255);
        room.settle();
        expect([pageOf(a, 'a'), pageOf(b, 'a')], [255, 255]);
        final c = room.add('c');
        room.settle(3000);
        expect(pageOf(c, 'a'), 255);
        a.maglis.setMushafPage(null);
        room.settle();
        expect([for (final p in [a, b, c]) pageOf(p, 'a')], [null, null, null]);
      });
    });

    test('survives the trip, and older apps have none', () {
      MaglisPeerMeta read(Object json) => MaglisPeerMeta.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
      );
      expect(read(const MaglisPeerMeta(mushafPage: 604).toJson()).mushafPage, 604);
      expect(const MaglisPeerMeta().toJson(), isNot(contains('q')));
      expect(read({'n': 'old app', 'v': 1}).mushafPage, isNull);
      expect(read({'q': 'nonsense'}).mushafPage, isNull);
    });
  });
}
