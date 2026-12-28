import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/maglis/friends/friend_line.dart';
import 'package:the_great_quran/maglis/network/maglis_config.dart';
import 'package:the_great_quran/maglis/network/maglis_signal.dart';

import 'maglis_relay_fleet_test.dart' show Relay, settle;

/// How messages between friends travel over real sockets.

class Friend {
  final String key = MaglisCrypto.randomHex32();
  late final String id = MaglisIdentity.saved('friends', key).id;
  final List<(String, Map<String, dynamic>)> heard = [];
  final Set<String> knows = {};
  int opened = 0;
  late final RelayFriendLine line = RelayFriendLine(
    privateKey: key,
    knows: knows.contains,
    onMessage: (from, message) => heard.add((from, message)),
    onOpen: () => opened++,
  );

  List<Object?> get types => [for (final (_, message) in heard) message['t']];
}

Future<List<Friend>> friends(int count) async {
  final all = [for (int i = 0; i < count; i++) Friend()];
  for (final friend in all) {
    friend.knows.addAll([for (final other in all) other.id]);
    await friend.line.open();
    addTearDown(friend.line.close);
  }
  await until(() => all.every((friend) => friend.opened > 0));
  return all;
}

/// Waits as long as a busy computer needs, and a moment for what is too much.
Future<void> until(bool Function() isDone) async {
  for (int i = 0; i < 150 && !isDone(); i++) {
    await settle(100);
  }
  await settle(300);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MaglisClock.resetForTesting();
  });
  tearDown(() => MaglisConfig.setRelaysForTesting(null));

  test('each message arrives once, in order, and only where it should', () async {
    final relays = [await Relay.start(), await Relay.start()];
    MaglisConfig.setRelaysForTesting([for (final r in relays) r.url]);
    final [a, b, c] = await friends(3);
    expect([a.opened, b.opened, c.opened], [1, 1, 1], reason: 'not per relay');
    for (int i = 0; i < 10; i++) {
      a.line.send({'t': i}, [b.id]);
    }
    a.line.send({'t': 'all'}, [b.id, c.id]);
    await until(() => b.heard.length >= 11 && c.heard.isNotEmpty);
    expect(b.types, [for (int i = 0; i < 10; i++) i, 'all']);
    expect(c.types, ['all']);
    expect(b.heard.first.$1, a.id);
    expect(a.heard, isEmpty);
  });

  test('the relay learns neither who writes, nor to whom, nor what', () async {
    final relay = await Relay.start();
    MaglisConfig.setRelaysForTesting([relay.url]);
    final [a, b] = await friends(2);
    a.line.send({'t': 'ring', 'r': '49882', 'n': 'Ali'}, [b.id]);
    await until(() => b.heard.isNotEmpty);
    expect(b.types, ['ring']);
    final said = jsonEncode(relay.said);
    for (final secret in [a.id, b.id, '49882', 'Ali', 'ring']) {
      expect(said, isNot(contains(secret)));
    }
  });

  test('nobody can write in the name of a friend', () async {
    final relay = await Relay.start();
    MaglisConfig.setRelaysForTesting([relay.url]);
    final [a, b, c] = await friends(3);
    // C knows both IDs, and claims to be A.
    final forger = MaglisIdentity.saved('friends', c.key);
    final box = (await forger.seal(
      b.id,
      jsonEncode({'t': 'ring', 's': MaglisClock.seconds}),
    ))!;
    final address = MaglisCrypto.blindedTag(b.id);
    Future<void> put(Object? content) async => relay.tell({
      'pubkey': 'x',
      'created_at': MaglisClock.seconds,
      'content': content,
    });
    await put(jsonEncode({
      address: await MaglisCrypto.encrypt(
        jsonEncode({'f': a.id, 'x': base64Encode(box)}),
        b.id,
      ),
    }));
    for (final nonsense in [
      null, 7, '', '{', '[]', '{}', '{"$address":7}', '{"$address":"x"}',
      jsonEncode({address: await MaglisCrypto.encrypt('7', b.id)}),
      jsonEncode({address: await MaglisCrypto.encrypt('{"f":1}', b.id)}),
    ]) {
      await put(nonsense);
    }
    await settle();
    expect(b.heard, isEmpty);
    // It still listens.
    a.line.send({'t': 'here'}, [b.id]);
    await until(() => b.heard.isNotEmpty);
    expect(b.types, ['here']);
  });

  test('strangers and old letters are not heard', () async {
    final relay = await Relay.start();
    MaglisConfig.setRelaysForTesting([relay.url]);
    final [a, b] = await friends(2);
    b.knows.remove(a.id);
    a.line.send({'t': 'here'}, [b.id]);
    await settle(1000);
    expect(b.heard, isEmpty);
    b.knows.add(a.id);

    final identity = MaglisIdentity.saved('friends', a.key);
    for (final (age, isHeard) in [(7200, false), (-7200, false), (60, true)]) {
      final box = (await identity.seal(
        b.id,
        jsonEncode({'t': 'ring', 's': MaglisClock.seconds - age}),
      ))!;
      relay.tell({
        'content': jsonEncode({
          MaglisCrypto.blindedTag(b.id): await MaglisCrypto.encrypt(
            jsonEncode({'f': a.id, 'x': base64Encode(box)}),
            b.id,
          ),
        }),
      });
      await settle();
      expect(b.heard.isNotEmpty, isHeard, reason: '$age s');
    }
  });

  test('comes back after the relay was gone, and says so', () async {
    final relay = await Relay.start();
    MaglisConfig.setRelaysForTesting([relay.url]);
    final [a, b] = await friends(2);
    final port = relay.server.port;
    await relay.stop();
    await settle();
    await Relay.start(port);
    a.line.check();
    b.line.check();
    await until(() => a.opened > 1 && b.opened > 1);
    expect([a.opened, b.opened], [2, 2]);
    a.line.send({'t': 'here'}, [b.id]);
    await until(() => b.heard.isNotEmpty);
    expect(b.types, ['here']);
  });

  test('a phone with a wrong clock learns the time and is heard', () async {
    final relay = await Relay.start();
    relay.clock = const Duration(hours: 1);
    MaglisConfig.setRelaysForTesting([relay.url]);
    final [a, b] = await friends(2);
    a.line.send({'t': 'lost'}, [b.id]);
    await until(() => a.opened > 1);
    expect(relay.timeRequests, greaterThan(0));
    expect(a.opened, 2, reason: 'asks to say again what was lost');
    a.line.send({'t': 'here'}, [b.id]);
    await until(() => b.types.contains('here'));
    expect(b.types, contains('here'));
  });

  test('what was said last still leaves when the app is left', () async {
    final relay = await Relay.start();
    MaglisConfig.setRelaysForTesting([relay.url]);
    final [a, b] = await friends(2);
    a.line.send({'t': 'bye'}, [b.id]);
    await a.line.close();
    await until(() => b.heard.isNotEmpty);
    expect(b.types, ['bye']);
    expect(relay.clients, hasLength(1));
  });

  test('many friends are told in letters a relay accepts', () async {
    final relay = await Relay.start();
    MaglisConfig.setRelaysForTesting([relay.url]);
    final [a, b] = await friends(2);
    a.line.send({'t': 'hi'}, [
      for (int i = 0; i < 44; i++)
        MaglisIdentity.saved('friends', MaglisCrypto.randomHex32()).id,
      b.id,
    ]);
    await until(() => b.heard.isNotEmpty);
    expect(b.types, ['hi']);
    expect(relay.said, hasLength(3));
    for (final event in relay.said) {
      expect(jsonEncode(event).length, lessThan(16000));
    }
  });
}
