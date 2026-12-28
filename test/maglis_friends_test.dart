import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart'; // ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/maglis/friends/friend_line.dart';
import 'package:the_great_quran/maglis/friends/friend_store.dart';
import 'package:the_great_quran/maglis/friends/maglis_friends.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/maglis/network/maglis_signal.dart';

import 'fakes.dart';
import 'maglis_simulator.dart';

/// Becoming friends, seeing who is here, and calling each other. How their
/// messages travel is tested in maglis_friend_line_test.dart.

/// Carries messages between the open apps after a moment, and can lose them.
class World {
  final FakeAsync async;
  final Map<String, FakeLine> open = {};
  final List<String> sent = [];
  bool Function(String type)? loses;

  World(this.async);
  void settle([int ms = 1000]) => async.elapse(Duration(milliseconds: ms));
  int count(String type) => sent.where((t) => t == type).length;
}

class FakeLine implements FriendLine {
  final World world;
  final String id;
  final bool Function(String id) knows;
  final void Function(String from, Map<String, dynamic> message) onMessage;
  final void Function() onOpen;

  FakeLine(this.world, this.id, this.knows, this.onMessage, this.onOpen);

  @override
  void open() => Timer(const Duration(milliseconds: 500), () {
    world.open[id] = this;
    onOpen();
  });

  @override
  Future<void> close() async {
    if (world.open[id] == this) world.open.remove(id);
  }

  @override
  void send(Map<String, dynamic> message, Iterable<String> to) {
    if (world.open[id] != this) return;
    // As it would arrive, and nothing in it is shared.
    final copy = jsonEncode(message);
    for (final other in to.toList()) {
      world.sent.add(message['t'] as String);
      if (world.loses?.call(message['t'] as String) ?? false) continue;
      Timer(const Duration(milliseconds: 50), () {
        final line = world.open[other];
        if (line == null || !line.knows(id)) return;
        line.onMessage(id, jsonDecode(copy) as Map<String, dynamic>);
      });
    }
  }

  @override
  void check() {}
}

class MemoryStore extends FriendStore {
  int saves = 0;
  @override
  Future<void> load() async => privateKey = MaglisCrypto.randomHex32();
  @override
  Future<void> save() async => saves++;
}

class Person {
  final World world;
  final String name;
  final MaglisController maglis;
  final MemoryStore store = MemoryStore();
  late final MaglisFriends friends;
  final List<String> added = [], ended = [], joined = [];

  /// What joining a meeting leads to, and how long it takes.
  bool canJoin = true;
  int joinMs = 1000;

  Person(this.world, this.name, [MaglisController? controller])
    : maglis =
          controller ??
          (MaglisController.forTesting(meeting('00000'))
            ..showSessionForTesting(null)) {
    maglis.setLocalDisplayName(name);
    friends =
        MaglisFriends(
            maglis: maglis,
            store: store,
            openLine:
                ({
                  required privateKey,
                  required knows,
                  required onMessage,
                  required onOpen,
                }) => FakeLine(
                  world,
                  MaglisIdentity.saved('friends', privateKey).id,
                  knows,
                  onMessage,
                  onOpen,
                ),
          )
          ..onAdded = ((friend) => added.add(friend.name))
          ..onCallEnded = ((friend, end) => ended.add('${friend.name} ${end.name}'))
          ..onJoin = (code) async {
            await Future<void>.delayed(Duration(milliseconds: joinMs));
            if (canJoin) {
              joined.add(code);
              maglis.showSessionForTesting(meeting(code));
            }
            return canJoin;
          };
    unawaited(friends.start());
    world.async.flushMicrotasks();
  }

  static MaglisActiveSession meeting(String code, {String peer = 'x'}) =>
      MaglisActiveSession(
        roomCode: code,
        localPeerId: '$peer$code',
        net: FakeNetwork(),
        page: 1,
        cursor: (surah: 1, ayah: 1, word: null),
      );

  String get id => MaglisIdentity.saved('friends', store.privateKey).id;
  MaglisFriend friend(Person other) =>
      friends.friends.firstWhere((f) => f.id == other.id);
  bool sees(Person other) =>
      friends.friends.any((f) => f.id == other.id && friends.isOnline(f));

  void call(Person other, {String code = '49882'}) {
    maglis.showSessionForTesting(meeting(code));
    friends.ring(friend(other));
  }

  /// Is in a meeting with nobody else.
  void goInto(String code) => maglis.showSessionForTesting(meeting(code));

  String? get state => friends.call?.state.name;
}

void world(void Function(World world) body) => fakeAsync((async) {
  final world = World(async);
  body(world);
  // Nothing may go on once nobody is there.
  for (final line in List.of(world.open.values)) {
    unawaited(line.close());
  }
});

/// Two people who are friends already, with their apps open.
(Person, Person) pair(World world) {
  final a = Person(world, 'Ali'), b = Person(world, 'Bilal');
  befriend(a, b);
  world.settle();
  expect([a.sees(b), b.sees(a)], [true, true]);
  world.sent.clear();
  return (a, b);
}

void befriend(Person a, Person b) {
  for (final (one, other) in [(a, b), (b, a)]) {
    one.store.friends.add(MaglisFriend(id: other.id, name: other.name));
    one.friends
      ..isAppVisible = false
      ..isAppVisible = true;
  }
}

void main() {
  setUpAll(setUpSimulator);

  group('in a meeting', () {
    /// Two people in one meeting whose apps can also reach each other outside.
    void meet(void Function(Room room, World world, Person a, Person b) body) =>
        simulate((room) {
          final [a, b] = room.join(2, host: 'a');
          final world = World(room.async);
          final ali = Person(world, 'Ali', a.maglis);
          final bilal = Person(world, 'Bilal', b.maglis);
          room.settle();
          body(room, world, ali, bilal);
          ali.friends.isAppVisible = false;
          bilal.friends.isAppVisible = false;
        });

    test('both agree, and both have each other then', () {
      meet((room, world, a, b) {
        expect(world.open, isEmpty, reason: 'nobody has a friend yet');
        a.friends.ask('b');
        room.settle(1000);
        expect(a.friends.isAsked('b'), isTrue);
        expect(a.friends.friends, isEmpty, reason: 'not without their yes');
        final request = b.friends.requests.single;
        expect(request.friend.name, 'Ali');
        b.friends.answerRequest(request, isWelcome: true);
        room.settle(2000);
        expect([a.added, b.added], [
          ['Bilal'],
          ['Ali'],
        ]);
        expect([a.sees(b), b.sees(a)], [true, true]);
        expect(a.friends.friendBehind('b')?.name, 'Bilal');
        expect(b.friends.friendBehind('a')?.name, 'Ali');
        expect(b.friends.requests, isEmpty);
        expect(b.friend(a).token, isNull, reason: 'they know us');
        expect(a.store.asks, isEmpty, reason: 'works once');
      });
    });

    test('a request that is declined stays declined', () {
      meet((room, world, a, b) {
        a.friends.ask('b');
        room.settle();
        b.friends.answerRequest(b.friends.requests.single, isWelcome: false);
        a.friends.ask('b');
        room.settle(2000);
        expect(b.friends.requests, isEmpty);
        expect([a.friends.friends, b.friends.friends], [isEmpty, isEmpty]);
      });
    });

    test('two who ask each other need no other yes', () {
      meet((room, world, a, b) {
        a.friends.ask('b');
        b.friends.ask('a');
        room.settle(3000);
        expect([a.friends.requests, b.friends.requests], [isEmpty, isEmpty]);
        expect([a.friends.friends.length, b.friends.friends.length], [1, 1]);
        expect([a.friend(b).token, b.friend(a).token], [null, null]);
      });
    });

    test('a yes that is lost is said again until it is heard', () {
      meet((room, world, a, b) {
        a.friends.ask('b');
        room.settle(1000);
        world.loses = (_) => true;
        b.friends.answerRequest(b.friends.requests.single, isWelcome: true);
        room.settle(5000);
        expect(a.friends.friends, isEmpty);
        world.loses = null;
        room.settle(50000);
        expect([a.sees(b), b.sees(a)], [true, true]);
      });
    });

    test('whoever was removed can become a friend again, from both sides', () {
      for (final asksAgain in ['removed', 'remover']) {
        meet((room, world, a, b) {
          a.friends.ask('b');
          room.settle(1000);
          b.friends.answerRequest(b.friends.requests.single, isWelcome: true);
          room.settle(1000);
          a.friends.remove(a.friend(b));
          room.settle(1000);
          expect(a.friends.friends, isEmpty);
          expect(b.sees(a), isFalse);
          expect(b.friends.friendBehind('a'), isNull);
          if (asksAgain == 'removed') {
            b.friends.ask('a');
            room.settle(1000);
            a.friends.answerRequest(a.friends.requests.single, isWelcome: true);
          } else {
            a.friends.ask('b');
          }
          room.settle(2000);
          expect([a.sees(b), b.sees(a)], [true, true], reason: asksAgain);
          expect([a.friends.friends.length, b.friends.friends.length], [1, 1]);
        });
      }
    });

    test('one person cannot fill the screen with requests', () {
      meet((room, world, a, b) {
        for (int i = 0; i < 50; i++) {
          a.maglis.whisper('b', {
            'friend': MaglisCrypto.randomHex32(),
            'n': 'x' * 500,
            'k': 'k$i',
          });
        }
        for (final nonsense in [
          <String, dynamic>{},
          {'friend': 7, 'k': 'k'},
          {'friend': 'short', 'k': 'k'},
          {'friend': b.id, 'n': 'yourself', 'k': 'k'},
        ]) {
          a.maglis.whisper('b', nonsense);
        }
        room.settle(1000);
        expect(b.friends.requests, hasLength(1));
        expect(b.friends.requests.single.friend.name, hasLength(30));
      });
    });

    test('the others in the room hear nothing of it', () {
      simulate((room) {
        final phones = room.join(3, host: 'a');
        final world = World(room.async);
        final people = [
          for (final phone in phones) Person(world, phone.id, phone.maglis),
        ];
        people.first.friends.ask('b');
        room.settle(1000);
        expect(people[1].friends.requests, hasLength(1));
        expect(people[2].friends.requests, isEmpty);
        for (final person in people) {
          person.friends.isAppVisible = false;
        }
      });
    });
  });

  group('who is here', () {
    test('is seen at once, and gone when the app is left', () {
      world((world) {
        final (a, b) = pair(world);
        b.friends.isAppVisible = false;
        world.settle();
        expect(a.sees(b), isFalse);
        b.friends.isAppVisible = true;
        world.settle();
        expect([a.sees(b), b.sees(a)], [true, true]);
      });
    });

    test('an app that died is gone after about two minutes', () {
      world((world) {
        final (a, b) = pair(world);
        world.settle(20 * 60000);
        expect(a.sees(b), isTrue, reason: 'as long as it is there');
        world.open.remove(b.id);
        world.settle(80000);
        expect(a.sees(b), isTrue, reason: 'a bad moment is no reason');
        world.settle(60000);
        expect(a.sees(b), isFalse);
      });
    });

    test('losing a third of all messages hides nobody', () {
      world((world) {
        final (a, b) = pair(world);
        int n = 0;
        world.loses = (_) => n++ % 3 == 0;
        for (int i = 0; i < 60; i++) {
          world.settle(45000);
          expect([a.sees(b), b.sees(a)], [true, true], reason: 'beat $i');
        }
      });
    });

    test('two who missed each other meet later', () {
      world((world) {
        world.loses = (_) => true;
        final a = Person(world, 'Ali'), b = Person(world, 'Bilal');
        befriend(a, b);
        world.settle(5000);
        expect(a.sees(b), isFalse);
        world.loses = null;
        world.settle(7 * 60000);
        expect([a.sees(b), b.sees(a)], [true, true]);
      });
    });

    test('friends who are away cost next to nothing', () {
      world((world) {
        final a = Person(world, 'Ali'), b = Person(world, 'Bilal');
        befriend(a, b);
        b.friends.isAppVisible = false;
        world.settle();
        world.sent.clear();
        world.settle(60 * 60000);
        expect(world.sent.length, lessThanOrEqualTo(11), reason: 'in an hour');
      });
    });

    test('nobody without friends is connected at all', () {
      world((world) {
        Person(world, 'Ali');
        world.settle(10000);
        expect(world.open, isEmpty);
      });
    });

    test('a new name is learned and kept', () {
      world((world) {
        final (a, b) = pair(world);
        b.maglis.setLocalDisplayName('Abu Bakr');
        world.settle(46000);
        expect(a.friend(b).name, 'Abu Bakr');
        expect(a.store.saves, 1, reason: 'only when it changes');
        final title = a.friend(b).title.replaceAll(RegExp('[\u2068\u2069]'), '');
        expect(title, 'Abu Bakr (Bilal)', reason: 'still recognised');
        a.friends.setAlias(a.friend(b), '  Uncle ');
        expect(a.friend(b).title, 'Uncle');
        b.maglis.setLocalDisplayName('Bilal');
        world.settle(46000);
        expect(a.friend(b).title, 'Uncle', reason: 'our name for them stays');
        a.friends.setAlias(a.friend(b), '');
        expect(a.friend(b).title, 'Bilal', reason: 'as in the beginning');
        expect(b.friend(a).title, 'Ali');
      });
    });

    test('whoever had no name is not shown with brackets', () {
      final friend = MaglisFriend(id: 'a', name: '')..rename('Ali');
      expect(friend.title, 'Ali');
    });

    test('and who is in a meeting', () {
      world((world) {
        final (a, b) = pair(world);
        expect(a.friends.isInMeeting(a.friend(b)), isFalse);
        b.goInto('11111');
        world.settle();
        expect(a.friends.isInMeeting(a.friend(b)), isTrue);
        b.friends.isAppVisible = false;
        world.settle();
        expect(a.friends.isInMeeting(a.friend(b)), isTrue, reason: 'still in it');
        b.maglis.showSessionForTesting(null);
        world.settle();
        expect([a.sees(b), a.friends.isInMeeting(a.friend(b))], [false, false]);
      });
    });

    test('called lately, here, and new come in this order', () {
      world((world) {
        final a = Person(world, 'Ali');
        final now = DateTime.now().millisecondsSinceEpoch;
        const day = 86400000;
        MaglisFriend friend(String id, {int added = 90, int? called}) =>
            MaglisFriend(
              id: id,
              name: id,
              addedAt: now - added * day,
              calledAt: called == null ? 0 : now - called * day,
            );
        final all = [
          friend('old, called long ago', called: 50),
          friend('new', added: 2),
          friend('newer', added: 1),
          friend('here'),
          friend('here, called once', called: 30),
          friend('called', called: 3),
          friend('just called', called: 0),
        ];
        for (final order in [all, all.reversed.toList()]) {
          a.friends.showForTesting(
            friends: order,
            online: {'here', 'here, called once'},
          );
          expect(
            [for (final f in a.friends.friends) f.id],
            [for (final f in all.reversed) f.id],
          );
        }
      });
    });

    test('strangers are not heard', () {
      world((world) {
        final (a, _) = pair(world);
        final stranger = Person(world, 'Stranger');
        stranger.store.friends.add(MaglisFriend(id: a.id, name: 'Ali'));
        stranger.friends
          ..isAppVisible = false
          ..isAppVisible = true;
        world.settle();
        stranger.call(a);
        world.settle();
        expect(a.state, isNull);
        expect(a.friends.friends, hasLength(1));
        expect(stranger.sees(a), isFalse);
      });
    });
  });

  group('a call', () {
    test('rings, and brings them into the meeting', () {
      world((world) {
        final (a, b) = pair(world);
        a.call(b);
        world.settle();
        expect([a.state, b.state], ['ringingThere', 'ringingHere']);
        expect(b.friends.call!.friend.name, 'Ali');
        unawaited(b.friends.accept());
        world.settle(500);
        expect([a.state, b.state], [null, 'joining']);
        world.settle();
        expect(b.state, isNull);
        expect(b.joined, ['49882']);
        expect([a.maglis.inSession, a.ended, b.ended], [true, isEmpty, isEmpty]);
      });
    });

    test('that is declined closes the empty meeting', () {
      world((world) {
        final (a, b) = pair(world);
        a.call(b);
        world.settle();
        b.friends.hangUp();
        world.settle();
        expect([a.state, b.state], [null, null]);
        expect(a.ended, ['Bilal declined']);
        expect(a.maglis.inSession, isFalse);
        world.settle(60000);
        expect(b.state, isNull, reason: 'it does not start to ring again');
      });
    });

    test('from a meeting that was open before leaves it open', () {
      for (final how in ['declined', 'given up', 'not answered']) {
        world((world) {
          final (a, b) = pair(world);
          a.goInto('49882');
          a.friends.ring(a.friend(b), staysHere: true);
          world.settle();
          expect(b.state, 'ringingHere', reason: how);
          switch (how) {
            case 'declined':
              b.friends.hangUp();
            case 'given up':
              a.friends.hangUp();
          }
          world.settle(60000);
          expect(a.friends.call, isNull, reason: how);
          expect(a.maglis.inSession, isTrue, reason: how);

          // The next one is a meeting that was only opened for them.
          a.call(b, code: '11111');
          world.settle();
          b.friends.hangUp();
          world.settle();
          expect(a.maglis.inSession, isFalse, reason: how);
        });
      }
    });

    test('that nobody answers ends by itself on both sides', () {
      world((world) {
        final (a, b) = pair(world);
        a.call(b);
        world.settle(40000);
        expect(b.state, 'ringingHere', reason: 'all the time');
        world.settle(12000);
        expect(a.ended, ['Bilal noAnswer']);
        expect([a.state, b.state], [null, null]);
        expect(a.maglis.inSession, isFalse);
      });
    });

    test('that the caller gives up stops ringing', () {
      world((world) {
        final (a, b) = pair(world);
        a.call(b);
        world.settle();
        a.friends.hangUp();
        world.settle(200);
        expect([a.state, b.state], [null, null]);
        expect(a.maglis.inSession, isFalse);
        expect(a.ended, isEmpty);
      });
    });

    test('that was given up does not ring again for a late message', () {
      world((world) {
        final (a, b) = pair(world);
        a.call(b);
        world.settle();
        final id = a.friends.call!.id;
        a.friends.hangUp();
        world.settle(200);
        world.open[a.id]!.send({'t': 'ring', 'c': id, 'r': '49882'}, [b.id]);
        world.settle(200);
        expect(b.state, isNull);
      });
    });

    test('ends when the caller leaves the meeting', () {
      world((world) {
        final (a, b) = pair(world);
        a.call(b);
        world.settle();
        a.maglis.showSessionForTesting(null);
        world.settle(200);
        expect([a.state, b.state], [null, null]);
      });
    });

    test('stops ringing when the app of the caller dies', () {
      world((world) {
        final (a, b) = pair(world);
        a.call(b);
        world.settle();
        world.open.remove(a.id);
        world.settle(14000);
        expect(b.state, isNull);
      });
    });

    test('does not leave a meeting where somebody else has come', () {
      world((world) {
        final (a, b) = pair(world);
        a.call(b);
        final net = FakeNetwork()..participantCount = 2;
        a.maglis.showSessionForTesting(
          MaglisActiveSession(
            roomCode: '49882',
            localPeerId: 'x49882',
            net: net,
            page: 1,
            cursor: (surah: 1, ayah: 1, word: null),
          ),
        );
        world.settle();
        b.friends.hangUp();
        world.settle();
        expect(a.ended, ['Bilal declined']);
        expect(a.maglis.inSession, isTrue);
      });
    });

    test('every answer gets through although messages are lost', () {
      for (final answer in ['yes', 'no']) {
        world((world) {
          final (a, b) = pair(world);
          int n = 0;
          // The first ring, and the first two answers.
          world.loses = (type) =>
              type == 'ring' && n++ == 0 || type == answer && n++ < 5;
          a.call(b);
          world.settle(5000);
          expect(b.state, 'ringingHere');
          answer == 'yes' ? unawaited(b.friends.accept()) : b.friends.hangUp();
          world.settle(20000);
          expect([a.state, b.state], [null, null], reason: answer);
          expect(a.ended, answer == 'yes' ? isEmpty : ['Bilal declined']);
          expect(world.count(answer), greaterThan(1));
        });
      }
    });

    test('of somebody in another meeting is answered with busy', () {
      world((world) {
        final (a, b) = pair(world);
        b.maglis.showSessionForTesting(Person.meeting('11111'));
        a.call(b);
        world.settle();
        expect(b.state, isNull);
        expect(a.ended, ['Bilal busy']);
        expect(b.maglis.roomCode, '11111');
      });
    });

    test('of a third person does not disturb the one that rings', () {
      world((world) {
        final (a, b) = pair(world);
        final c = Person(world, 'Umar');
        befriend(c, b);
        world.settle();
        a.call(b);
        world.settle();
        c.call(b, code: '22222');
        world.settle();
        expect(c.ended, ['Bilal busy']);
        expect(b.friends.call!.friend.name, 'Ali');
        expect(b.friends.call!.code, '49882');
      });
    });

    test('from both at once becomes one meeting', () {
      for (final apart in [0, 20, 49, 51, 300]) {
        world((world) {
          final (a, b) = pair(world);
          a.call(b, code: '11111');
          world.settle(apart);
          // Later than this the second one rings already and cannot call.
          if (b.state == null) b.call(a, code: '22222');
          if (b.state == 'ringingHere') unawaited(b.friends.accept());
          world.settle(20000);
          expect([a.state, b.state], [null, null], reason: '$apart');
          expect(a.maglis.roomCode, b.maglis.roomCode, reason: '$apart');
          expect(a.maglis.roomCode, isNotEmpty);
          expect([a.ended, b.ended], [isEmpty, isEmpty], reason: '$apart');
        });
      }
    });

    test('that cannot be joined says so', () {
      world((world) {
        final (a, b) = pair(world);
        b.canJoin = false;
        a.call(b);
        world.settle();
        unawaited(b.friends.accept());
        world.settle(3000);
        expect(b.state, isNull);
        expect(b.ended, ['Ali failed']);
      });
    });

    test('given up while the other one joins ends for both', () {
      world((world) {
        final (a, b) = pair(world);
        b.joinMs = 5000;
        world.loses = (type) => type == 'yes';
        a.call(b);
        world.settle();
        unawaited(b.friends.accept());
        world.settle();
        a.friends.hangUp();
        world.settle(200);
        expect([a.state, b.state], [null, null]);
        expect(b.ended, isEmpty);
      });
    });

    test('in the background rings no longer, and again on return', () {
      world((world) {
        final (a, b) = pair(world);
        a.call(b);
        world.settle();
        b.friends.isAppVisible = false;
        expect(b.state, isNull);
        world.settle(3000);
        expect(a.state, 'ringingThere', reason: 'they did not decline');
        b.friends.isAppVisible = true;
        world.settle(6000);
        expect(b.state, 'ringingHere');
      });
    });

    test('goes on while the caller looks at another app', () {
      world((world) {
        final (a, b) = pair(world);
        a.call(b);
        world.settle();
        a.friends.isAppVisible = false;
        world.settle(20000);
        expect(b.state, 'ringingHere');
        a.friends.hangUp();
        world.settle(200);
        expect(b.state, isNull);
        world.settle();
        expect(world.open.containsKey(a.id), isFalse);
        expect(b.sees(a), isFalse);
      });
    });

    test('ends when they are removed meanwhile', () {
      world((world) {
        final (a, b) = pair(world);
        a.call(b);
        world.settle();
        b.friends.remove(b.friend(a));
        world.settle();
        expect([a.state, b.state], [null, null]);
        expect(b.friends.friends, isEmpty);
      });
    });
  });

  group('asking to join', () {
    test('brings us into their meeting once they agree', () {
      world((world) {
        final (a, b) = pair(world);
        b.goInto('11111');
        a.friends.askToJoin(a.friend(b));
        world.settle();
        expect([a.state, b.state], ['ringingThere', 'ringingHere']);
        expect(b.friends.call!.asksToJoin, isTrue);
        expect(a.maglis.inSession, isFalse, reason: 'not without their yes');
        unawaited(b.friends.accept());
        world.settle(500);
        expect([a.state, b.state], ['joining', null]);
        world.settle();
        expect(a.joined, ['11111']);
        expect(b.joined, isEmpty);
        expect([a.state, a.ended, b.ended], [null, isEmpty, isEmpty]);
      });
    });

    test('and hearing no leaves everything as it was', () {
      world((world) {
        final (a, b) = pair(world);
        b.goInto('11111');
        a.friends.askToJoin(a.friend(b));
        world.settle();
        b.friends.hangUp();
        world.settle(60000);
        expect(a.ended, ['Bilal declined']);
        expect([a.state, b.state], [null, null]);
        expect([a.maglis.inSession, b.maglis.roomCode], [false, '11111']);
      });
    });

    test('gets no code from anybody who did not say yes', () {
      world((world) {
        final (a, b) = pair(world);
        final heard = <String>[];
        b.goInto('11111');
        final line = world.open[a.id]!;
        world.open[a.id] = FakeLine(world, a.id, line.knows, (from, message) {
          heard.add(jsonEncode(message));
          line.onMessage(from, message);
        }, () {});
        a.friends.askToJoin(a.friend(b));
        world.settle(60000);
        expect(heard, isNotEmpty);
        expect(heard.join(), isNot(contains('11111')));
      });
    });

    test('a yes counts only for the meeting it was said in', () {
      world((world) {
        final (a, b) = pair(world);
        b.goInto('11111');
        world.loses = (type) => type == 'yes';
        a.friends.askToJoin(a.friend(b));
        world.settle();
        unawaited(b.friends.accept());
        b.goInto('22222');
        world.loses = null;
        world.settle(6000);
        expect(a.joined, ['11111']);
      });
    });

    test('every answer gets through although messages are lost', () {
      for (final answer in ['yes', 'no']) {
        world((world) {
          final (a, b) = pair(world);
          b.goInto('11111');
          int n = 0;
          world.loses = (type) =>
              type == 'ring' && n++ == 0 || type == answer && n++ < 5;
          a.friends.askToJoin(a.friend(b));
          world.settle(5000);
          answer == 'yes' ? unawaited(b.friends.accept()) : b.friends.hangUp();
          world.settle(20000);
          expect([a.state, b.state], [null, null]);
          expect(a.joined, answer == 'yes' ? ['11111'] : isEmpty);
        });
      }
    });

    test('is not possible in a meeting that is full or over', () {
      world((world) {
        final (a, b) = pair(world);
        a.friends.askToJoin(a.friend(b));
        world.settle();
        expect(a.ended, ['Bilal failed']);
        final session = Person.meeting('11111');
        (session.net as FakeNetwork).participantCount = 4;
        b.maglis.showSessionForTesting(session);
        a.friends.askToJoin(a.friend(b));
        world.settle();
        expect(a.ended.last, 'Bilal full');
        expect(b.state, isNull);
      });
    });

    test('ends when they leave, when we give up, and when nobody answers', () {
      for (final end in ['leave', 'give up', 'wait', 'other meeting', 'away']) {
        world((world) {
          final (a, b) = pair(world);
          b.goInto('11111');
          a.friends.askToJoin(a.friend(b));
          world.settle();
          switch (end) {
            case 'leave':
              b.maglis.showSessionForTesting(null);
            case 'give up':
              a.friends.hangUp();
            case 'other meeting':
              a.goInto('33333');
            case 'away':
              a.friends.isAppVisible = false;
          }
          world.settle(end == 'wait' ? 60000 : 500);
          expect([a.state, b.state], [null, null], reason: end);
          expect(a.ended, switch (end) {
            'leave' => ['Bilal failed'],
            'wait' => ['Bilal noAnswer'],
            _ => isEmpty,
          });
          expect(a.joined, isEmpty);
          if (end == 'other meeting') expect(a.maglis.roomCode, '33333');
        });
      }
    });

    test('while they call us brings us together at once', () {
      for (final apart in [0, 20, 49, 51, 300]) {
        world((world) {
          final (a, b) = pair(world);
          b.goInto('11111');
          a.friends.askToJoin(a.friend(b));
          world.settle(apart);
          b.friends.ring(b.friend(a));
          if (b.state == 'ringingHere') unawaited(b.friends.accept());
          world.settle(20000);
          expect([a.state, b.state], [null, null], reason: '$apart');
          expect(a.joined, ['11111'], reason: '$apart');
          expect([a.ended, b.ended], [isEmpty, isEmpty], reason: '$apart');
        });
      }
    });

    test('waits until they have answered somebody else', () {
      world((world) {
        final (a, b) = pair(world);
        final c = Person(world, 'Umar');
        befriend(c, b);
        b.goInto('11111');
        world.settle();
        a.friends.askToJoin(a.friend(b));
        world.settle();
        c.friends.askToJoin(c.friend(b));
        world.settle();
        expect(b.friends.call!.friend.name, 'Ali');
        b.friends.hangUp();
        world.settle(5000);
        expect(b.friends.call!.friend.name, 'Umar');
      });
    });
  });

  group('what is kept', () {
    test('the key stays the same, and so do the friends', () async {
      SharedPreferences.setMockInitialValues({});
      final first = FriendStore();
      await first.load();
      first.friends.addAll([
        MaglisFriend(id: 'a', name: 'Ali'),
        MaglisFriend(
          id: 'b',
          name: 'بلال 🌙',
          firstName: 'Bilal',
          alias: 'Uncle',
          token: 'k',
          addedAt: 1,
          calledAt: 2,
        ),
      ]);
      first.asks.add('word');
      await first.save();
      final again = FriendStore();
      await again.load();
      expect(again.privateKey, first.privateKey);
      expect(again.asks, ['word']);
      expect(
        [for (final f in again.friends) (f.id, f.name, f.token)],
        [('a', 'Ali', null), ('b', 'بلال 🌙', 'k')],
      );
      final b = again.friends.last;
      expect((b.firstName, b.alias), ('Bilal', 'Uncle'));
      expect((b.addedAt, b.calledAt), (1, 2));
    });

    test('friends from before there were other names are read, too', () async {
      SharedPreferences.setMockInitialValues({
        'maglis_friend_key': 'ab' * 32,
        'maglis_friends': '[{"id": "a", "n": "Ali"}]',
      });
      final store = FriendStore();
      await store.load();
      expect(store.friends.single.title, 'Ali');
    });

    test('damage does not cost the key', () async {
      for (final damage in ['', '{', '7', '[7, {}, null, {"id": 3}]']) {
        SharedPreferences.setMockInitialValues({
          'maglis_friend_key': 'ab' * 32,
          'maglis_friends': damage,
        });
        final store = FriendStore();
        await store.load();
        expect(store.privateKey, 'ab' * 32);
        expect(store.friends, isEmpty, reason: damage);
      }
    });
  });
}
