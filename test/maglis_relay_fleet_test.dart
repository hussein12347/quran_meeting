import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_great_quran/maglis/network/maglis_config.dart';
import 'package:the_great_quran/maglis/network/maglis_relay.dart';
import 'package:the_great_quran/maglis/network/maglis_relay_fleet.dart';
import 'package:the_great_quran/maglis/network/maglis_signal.dart';

/// A small Nostr relay on this computer.
class Relay {
  final HttpServer server;
  final Set<WebSocket> clients = {};
  int connections = 0;

  /// What the phones said, other than plain pings.
  final List<String> heard = [];

  /// Repeated to whoever does not ask for new messages only, as real ones do.
  final List<Object?> said = [];

  /// Keeps connections open but no longer answers, like a dead mobile path.
  bool frozen = false;

  /// How far its time is from ours. Like the real ones, it refuses what is
  /// older than a minute or more than 15 minutes ahead.
  Duration? clock;
  int timeRequests = 0;

  Relay._(this.server) {
    server.listen((request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        timeRequests++;
        request.response.headers.date = DateTime.now().add(clock!);
        return request.response.close();
      }
      final ws = await WebSocketTransformer.upgrade(request);
      connections++;
      clients.add(ws);
      ws.listen((frame) {
        if (frozen) return;
        if (frame == 'ping') return ws.add('pong');
        final message = jsonDecode(frame as String) as List;
        heard.add(message[0] as String);
        if (message[0] == 'REQ') {
          if ((message[2] as Map)['limit'] != 0) {
            for (final event in said) {
              ws.add(jsonEncode(['EVENT', message[1], event]));
            }
          }
          ws.add(jsonEncode(['EOSE', message[1]]));
        }
        if (message[0] != 'EVENT') return;
        if (clock case final clock?) {
          final event = message[1] as Map;
          final age = DateTime.now().add(clock).millisecondsSinceEpoch ~/ 1000 -
              (event['created_at'] as int);
          final problem = age > 60
              ? 'invalid: ephemeral event expired'
              : age < -900
                  ? 'invalid: created_at too late'
                  : '';
          ws.add(jsonEncode(['OK', event['id'], problem.isEmpty, problem]));
          if (problem.isNotEmpty) return;
        }
        said.add(message[1]);
        for (final other in clients) {
          other.add(jsonEncode(['EVENT', 'sub', message[1]]));
        }
      }, onDone: () => clients.remove(ws));
    });
  }

  /// Tells everyone here something without checking it, as a relay may.
  void tell(Object? event) {
    for (final ws in clients) {
      ws.add(jsonEncode(['EVENT', 'sub', event]));
    }
  }

  /// All that was said here, as whoever knows the code can read it.
  Future<String> overhear(String code) async => [
    for (final event in said)
      await MaglisCrypto.decrypt((event as Map)['content'] as String, code),
  ].join('\n');

  static Future<Relay> start([int port = 0]) async {
    final relay =
        Relay._(await HttpServer.bind(InternetAddress.loopbackIPv4, port));
    addTearDown(relay.stop);
    return relay;
  }

  Future<void> stop() async {
    frozen = true;
    await server.close(force: true);
    await Future.wait([for (final ws in List.of(clients)) ws.close()]);
  }

  String get url => 'ws://127.0.0.1:${server.port}';
}

(MaglisRelayFleet, List<MaglisSignal>) join() {
  final fleet = MaglisRelayFleet(roomCode: '12345');
  final received = <MaglisSignal>[];
  fleet.onSignal = received.add;
  addTearDown(fleet.dispose);
  return (fleet, received);
}

/// Waits in the room like someone who opened it.
Future<(MaglisRelayFleet, List<MaglisSignal>)> host({
  String answer = 'join_ack',
}) async {
  final (fleet, received) = join();
  fleet.onSignal = (signal) {
    received.add(signal);
    if (signal.type == 'join_probe') {
      fleet.send(answer, targetId: signal.senderId);
    }
  };
  fleet.openReserve();
  await fleet.connect();
  await settle();
  await fleet.send('beacon');
  await settle(200);
  return (fleet, received);
}

Future<void> settle([int ms = 500]) => Future.delayed(Duration(milliseconds: ms));

List<String> types(List<MaglisSignal> signals) => [for (final s in signals) s.type];
int open(MaglisRelayFleet fleet) =>
    fleet.publicRelays.where((r) => r.isOpen).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  tearDown(() {
    MaglisConfig.setRelaysForTesting(null);
    MaglisClock.resetForTesting();
  });

  test('arrives once over every public relay, and only at its target', () async {
    final relays = [for (int i = 0; i < 3; i++) await Relay.start()];
    final reserve = await Relay.start();
    MaglisConfig.setRelaysForTesting([for (final r in relays) r.url],
        reserve: reserve.url);
    final (a, atA) = join();
    final (b, atB) = join();
    final (c, atC) = join();
    expect(await a.connect() && await b.connect() && await c.connect(), isTrue);
    await settle();
    expect([for (final r in relays) r.connections], [3, 3, 3]);
    expect(reserve.connections, 0, reason: 'not needed');

    await a.send('offer', targetId: b.localPeerId, data: {'x': 1});
    await a.send('beacon');
    await settle();
    expect(types(atB), ['offer', 'beacon']);
    expect(atB.first.data['x'], 1);
    expect(types(atC), ['beacon']);
    expect(atA, isEmpty, reason: 'never hears itself');
  });

  test('a signal sent while offline goes out later, the latest only', () async {
    final relay = await Relay.start();
    final port = relay.server.port;
    MaglisConfig.setRelaysForTesting([relay.url]);
    final (a, _) = join();
    final (b, atB) = join();
    await a.connect();
    await relay.stop();
    await settle(200);
    expect(a.isConnected, isFalse);
    await a.send('offer', targetId: b.localPeerId, data: {'r': 1});
    await a.send('offer', targetId: b.localPeerId, data: {'r': 2});
    await a.send('ice_batch', targetId: b.localPeerId);

    await Relay.start(port);
    await b.connect();
    a.networkChanged();
    await settle(1500);
    expect([for (final s in atB) '${s.type} ${s.data['r']}'],
        ['offer 2', 'ice_batch null']);
  });

  test('notices a relay that died without closing, and reconnects', () async {
    final relay = await Relay.start();
    MaglisConfig.setRelaysForTesting([relay.url]);
    final (a, _) = join();
    await a.connect();
    await settle(200);
    a.check();
    await settle(8500);
    expect(relay.connections, 1, reason: 'a healthy relay is left alone');
    relay.frozen = true;
    a.check();
    await settle(8500);
    expect(relay.connections, 2);
    expect(open(a), 1);
  });

  test('a relay that keeps failing is tried again, less and less often',
      () async {
    final gone = await Relay.start();
    final port = gone.server.port;
    await gone.stop();
    var opened = 0;
    final relay = MaglisRelay(
      url: Uri.parse('ws://127.0.0.1:$port'),
      tags: () => ['x'],
      onOpen: (_) => opened++,
      onEvent: (_, _) {},
    );
    addTearDown(relay.close);
    expect(await relay.open(), isFalse);
    expect(relay.isPausing, isTrue);
    final back = await Relay.start(port);
    await settle(5000);
    expect((opened, relay.isOpen, back.connections), (1, true, 1));
    relay.close();
    await settle(3500);
    expect(back.connections, 1, reason: 'closed for good');
  });

  for (final (name, off) in [
    ('slow', const Duration(hours: 1)),
    ('fast', const Duration(hours: -1)),
    ('two minutes slow', const Duration(minutes: 2)),
  ]) {
    test('a phone whose clock is $name still finds the others', () async {
      final relay = await Relay.start(), reserve = await Relay.start();
      relay.clock = off;
      MaglisConfig.setRelaysForTesting([relay.url], reserve: reserve.url);
      final (a, atA) = join();
      final (b, atB) = join();
      expect(await a.connect() && await b.connect(), isTrue);
      await settle(200);
      await a.send('beacon');
      await settle(800);
      await b.send('beacon');
      await settle(800);
      await a.send('offer', targetId: b.localPeerId);
      await settle(300);
      expect(types(atA), ['beacon']);
      expect(types(atB), contains('offer'));
      expect(relay.timeRequests, lessThanOrEqualTo(2), reason: 'asked once');
      expect(reserve.connections, 0);
    });
  }

  test('a meeting that has ended is not found again', () async {
    final relay = await Relay.start(), reserve = await Relay.start();
    MaglisConfig.setRelaysForTesting([relay.url], reserve: reserve.url);
    final (gone, _) = await host();
    gone.dispose();
    await settle(200);
    final (late, _) = join();
    expect(await late.findRoom(), MaglisJoinResult.notFound);
  });

  test('a right clock is never checked', () async {
    final relay = await Relay.start();
    relay.clock = Duration.zero;
    MaglisConfig.setRelaysForTesting([relay.url]);
    final (a, _) = join();
    await a.connect();
    for (int i = 0; i < 5; i++) {
      await a.send('beacon');
    }
    await settle(300);
    expect(relay.timeRequests, 0);
  });

  test('a moment without internet does not end joining', () async {
    final relay = await Relay.start();
    final port = relay.server.port;
    MaglisConfig.setRelaysForTesting([relay.url]);
    await relay.stop();
    final (a, _) = join();
    final connected = a.connect();
    await settle(1000);
    await Relay.start(port);
    expect(await connected, isTrue);
  });

  group('an outsider who knows the code', () {
    late Relay relay;
    late MaglisIdentity outsider;
    setUp(() async {
      relay = await Relay.start();
      outsider = MaglisIdentity('12345');
      MaglisConfig.setRelaysForTesting([relay.url]);
    });

    /// Says [message], signed by [signer], but under the name [from].
    Future<Map> forge(
      Map<String, dynamic> message, {
      required MaglisIdentity signer,
      required String from,
    }) async {
      final content = await MaglisCrypto.encrypt(jsonEncode(message), '12345');
      final frame = await signer.signEvent(const ['x'], content);
      return ((jsonDecode(frame) as List)[1] as Map)..['pubkey'] = from;
    }

    test('cannot say anything in the name of somebody else', () async {
      final (a, atA) = join();
      final (b, _) = join();
      await a.connect();
      await settle(200);
      const types = [
        'leave',
        'packet',
        'offer',
        'answer',
        'ice_batch',
        'reconnect_request',
        'join_ack',
        'join_wait',
        'join_reject',
      ];
      for (final type in types) {
        final signal = MaglisSignal(
          type: type,
          senderId: b.localPeerId,
          targetId: a.localPeerId,
          data: const {'ok': 1},
        );
        final box = await outsider.seal(
          a.localPeerId,
          jsonEncode(signal.toJson()),
        );
        for (final message in [
          signal.toJson(),
          {...signal.toJson(), 'u': b.localPeerId},
          {
            'x': {a.localPeerId: base64Encode(box!)},
          },
        ]) {
          relay.tell(
            await forge(message, signer: outsider, from: b.localPeerId),
          );
        }
        // Not even in their own, unless it is sealed.
        relay.tell(
          await forge(signal.toJson(), signer: outsider, from: outsider.id),
        );
      }
      await settle(300);
      expect(atA, isEmpty);

      // The same way works for whoever has the key.
      await b.connect();
      for (final type in types) {
        await b.send(type, targetId: a.localPeerId);
      }
      await settle();
      expect(types.toSet(), {for (final signal in atA) signal.type});
      expect({for (final s in atA) s.senderId}, {b.localPeerId});
    });

    test('cannot read what the others tell each other', () async {
      final (a, _) = join();
      final (b, atB) = join();
      final (c, atC) = join();
      for (final fleet in [a, b, c]) {
        await fleet.connect();
      }
      await settle(200);
      await a.send('offer', targetId: b.localPeerId, data: {'sdp': 'secret'});
      await a.send(
        'packet',
        members: [b.localPeerId, c.localPeerId],
        data: {'p': 'secret'},
      );
      await a.send('beacon');
      await settle();
      expect(types(atB), unorderedEquals(['offer', 'packet', 'beacon']));
      expect(types(atC), unorderedEquals(['packet', 'beacon']));
      final heard = await relay.overhear('12345');
      expect(heard, contains('beacon'));
      for (final hidden in ['secret', 'sdp', 'offer', 'packet']) {
        expect(heard, isNot(contains(hidden)));
      }
    });

    test('cannot send a message back, or keep one from arriving', () async {
      final (a, atA) = join();
      await a.connect();
      await settle(200);
      final b = MaglisIdentity('12345');
      final json = jsonEncode({'t': 'leave', 'd': <String, dynamic>{}});
      // What a wrote to b, returned as if b had written it.
      final own = await a.seal(
        MaglisSignal(
          type: 'leave',
          senderId: a.localPeerId,
          targetId: b.id,
          data: const {},
        ),
      );
      relay.tell(
        await forge(
          {
            'x': {a.localPeerId: base64Encode(own!)},
          },
          signer: outsider,
          from: b.id,
        ),
      );
      await settle(300);
      expect(atA, isEmpty);
      // The outsider is faster with a copy of what b says.
      final box = await b.seal(a.localPeerId, json);
      final real = await forge(
        {
          'x': {a.localPeerId: base64Encode(box!)},
        },
        signer: b,
        from: b.id,
      );
      relay
        ..tell({...real, 'pubkey': outsider.id})
        ..tell(real)
        ..tell(real);
      await settle(300);
      expect([for (final s in atA) (s.type, s.senderId)], [('leave', b.id)]);
    });

    test('nonsense disturbs nobody', () async {
      final (a, atA) = join();
      final (b, _) = join();
      await a.connect();
      await b.connect();
      await settle(200);
      for (final message in <Map<String, dynamic>>[
        {},
        {'x': 5},
        {'x': <String, dynamic>{}},
        {
          'x': {a.localPeerId: 5},
        },
        {
          'x': {a.localPeerId: '%%%'},
        },
        {
          'x': {a.localPeerId: base64Encode(List.filled(40, 7))},
        },
        {'t': 7, 'd': 'x'},
        {'t': 'beacon', 'd': 7},
      ]) {
        for (final name in [outsider.id, 'x', 'f' * 64, '']) {
          relay.tell(await forge(message, signer: outsider, from: name));
        }
      }
      for (final nonsense in [
        5,
        {'content': 5},
        {'content': 'x', 'pubkey': 5},
      ]) {
        relay.tell(nonsense);
      }
      await settle(300);
      expect(atA, isEmpty);
      await b.send('offer', targetId: a.localPeerId);
      await settle(300);
      expect(types(atA), ['offer']);
    });
  });

  group('the reserve (Cloudflare)', () {
    late Relay public, reserve;
    late String nowhere;

    setUp(() async {
      public = await Relay.start();
      reserve = await Relay.start();
      final gone = await Relay.start();
      nowhere = gone.url;
      await gone.stop();
      MaglisConfig.setRelaysForTesting([public.url], reserve: reserve.url);
    });

    test('a normal meeting costs one connection and two messages', () async {
      final (a, atA) = await host();
      final (b, atB) = join();
      expect(await b.findRoom(), MaglisJoinResult.success);
      b.onSignal = atB.add;
      expect(await b.connect(), isTrue);
      await b.send('beacon');
      for (final type in ['offer', 'ice_batch', 'ice_batch']) {
        await a.send(type, targetId: b.localPeerId);
        await b.send(type, targetId: a.localPeerId);
      }
      for (int i = 0; i < 20; i++) {
        await a.send('packet', members: [b.localPeerId]);
      }
      await settle();
      expect(atB, hasLength(greaterThanOrEqualTo(23)));
      expect(atA.length, greaterThanOrEqualTo(5));
      expect(reserve.connections, 1);
      expect(reserve.heard, ['REQ', 'EVENT']);
      expect(public.connections, 2, reason: 'one each, kept after looking');
    });

    test('finds a host although the public relays are blocked here', () async {
      final (a, atA) = await host();
      MaglisConfig.setRelaysForTesting([nowhere], reserve: reserve.url);
      final (b, atB) = join();
      expect(await b.findRoom(), MaglisJoinResult.success);
      b.onSignal = atB.add;
      await b.send('beacon');
      await settle(200);
      await a.send('offer', targetId: b.localPeerId);
      await settle(200);
      expect(types(atA), containsAllInOrder(['join_probe', 'beacon']));
      expect(types(atB), ['offer']);
    });

    test('finds a host who has nothing but the reserve', () async {
      MaglisConfig.setRelaysForTesting([nowhere], reserve: reserve.url);
      await host();
      MaglisConfig.setRelaysForTesting([public.url], reserve: reserve.url);
      final (b, _) = join();
      expect(await b.findRoom(), MaglisJoinResult.success);
    });

    test('hears a lonely host without Nostr once, not on every beat', () async {
      MaglisConfig.setRelaysForTesting([nowhere], reserve: reserve.url);
      final (a, _) = await host();
      for (int i = 0; i < 10; i++) {
        await a.send('beacon');
      }
      await settle();
      expect(reserve.heard, ['REQ', 'EVENT']);
    });

    test('is left again once somebody is heard publicly', () async {
      final (a, _) = await host();
      final (b, atB) = join();
      b.openReserve();
      await b.connect();
      await settle();
      // Goes out on both; whichever copy comes last must not matter.
      await b.send('beacon');
      await settle();
      final before = reserve.heard.length;
      await a.send('offer', targetId: b.localPeerId);
      await settle();
      expect(types(atB), ['offer']);
      expect(reserve.heard, hasLength(before));
    });

    test('a full room says so; an unknown one is not found', () async {
      await host(answer: 'join_reject');
      final (b, _) = join();
      expect(await b.findRoom(), MaglisJoinResult.full);
      final other = MaglisRelayFleet(roomCode: '54321');
      addTearDown(other.dispose);
      expect(await other.findRoom(), MaglisJoinResult.notFound);
    });

    test('a guarded room keeps us waiting until somebody answers', () async {
      for (final (type, data, result) in [
        ('join_ack', {'ok': 1}, MaglisJoinResult.success),
        ('join_reject', {'why': 'host'}, MaglisJoinResult.denied),
      ]) {
        final (a, atA) = await host(answer: 'join_wait');
        final (b, _) = join();
        var waits = 0;
        MaglisJoinResult? found;
        unawaited(
          b
              .findRoom(name: 'Umar', onWaiting: () => waits++)
              .then((r) => found = r),
        );
        await settle(1500);
        expect(waits, 1);
        expect(atA.first.data['n'], 'Umar');
        // An older app in the room, and those inside talking to each other.
        await a.send('join_ack', targetId: b.localPeerId);
        await a.send('beacon');
        await settle(1000);
        expect(found, isNull);
        await a.send(type, targetId: b.localPeerId, data: data);
        await settle(300);
        expect(found, result);
        a.dispose();
        b.dispose();
      }
    });

    test('its limit being used up does not matter', () async {
      MaglisConfig.setRelaysForTesting([public.url], reserve: nowhere);
      await host();
      final (b, _) = join();
      expect(await b.findRoom(), MaglisJoinResult.success);
    });
  });
}
