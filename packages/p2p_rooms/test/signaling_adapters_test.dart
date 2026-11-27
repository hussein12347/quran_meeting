@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show ZLibEncoder;
import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:p2p_rooms/src/signaling/io/relay_hub.dart';
import 'package:p2p_rooms/src/signaling/local_network_signaling_adapter_web.dart'
    as browser;
import 'package:p2p_rooms/src/signaling/ws/ws_connect_web.dart' as browser_ws;

SignalingSession session(String self,
        {bool host = false,
        Map<String, dynamic> hints = const <String, dynamic>{}}) =>
    SignalingSession(
        roomId: 'ROOM-1', selfId: self, isHost: host, hints: hints);

Matcher p2pError(P2PErrorCode code) =>
    throwsA(predicate((Object e) => e is P2PException && e.code == code));

void main() {
  group('ManualSignalingAdapter', () {
    late ManualSignalingAdapter alice;
    late ManualSignalingAdapter bob;

    setUp(() async {
      alice = ManualSignalingAdapter();
      bob = ManualSignalingAdapter();
      await alice.connect(session('alice'));
      await bob.connect(session('bob'));
    });

    final signal = <String, dynamic>{
      'v': 1,
      'b': <String, dynamic>{'sdp': 'v=0\r\n' * 400}
    };

    test('declares that it is offline-only and non-trickle', () {
      expect(alice.capabilities.canReachAnyPeer, isFalse);
      expect(alice.capabilities.supportsTrickleIce, isFalse);
      expect(alice.capabilities.supportsBroadcast, isFalse);
    });

    test('transfers a signal through a single code', () async {
      final received = bob.messages.first;
      await alice.sendSignal('bob', signal);
      expect(bob.receive(alice.latestOutgoing!.code), isTrue);
      final message = await received;
      expect(message.senderId, 'alice');
      expect(message.signal, signal);
    });

    test('compresses repetitive session descriptions', () async {
      await alice.sendSignal('bob', signal);
      expect(alice.latestOutgoing!.code.length, lessThan(600));
    });

    test('qr parts can be scanned in any order', () async {
      final big = <String, dynamic>{
        'v': 1,
        'b': <String, dynamic>{
          'sdp': List<String>.generate(
              300, (int i) => 'a=candidate:$i ${i * 7919 % 65535}').join('\n')
        }
      };
      await alice.sendSignal('bob', big);
      final parts = alice.latestOutgoing!.qrParts(maxChars: 200);
      expect(parts.length, greaterThan(2));
      expect(parts.every((String p) => p.length <= 200), isTrue);
      final received = bob.messages.first;
      final shuffled = parts.reversed.toList();
      for (var i = 0; i < shuffled.length - 1; i++) {
        expect(bob.receive(shuffled[i]), isFalse);
      }
      expect(bob.receive(shuffled.last), isTrue);
      expect((await received).signal, big);
    });

    test('rejects codes addressed to somebody else', () async {
      await alice.sendSignal('carol', signal);
      expect(() => bob.receive(alice.latestOutgoing!.code),
          p2pError(P2PErrorCode.invalidConfiguration));
    });

    test('rejects garbage and corrupted codes', () {
      expect(() => bob.receive('hello'),
          p2pError(P2PErrorCode.invalidConfiguration));
      expect(() => bob.receive('p2pm1:AAAA'),
          p2pError(P2PErrorCode.invalidConfiguration));
      expect(() => bob.receive('p2pm1~x~9~3~zz'),
          p2pError(P2PErrorCode.invalidConfiguration));
      expect(() => bob.receive('p2pm1:${'A' * 200000}'),
          p2pError(P2PErrorCode.invalidConfiguration));
    });

    test('refuses a code that expands far beyond its size', () {
      final bomb = const ZLibEncoder().encodeBytes(Uint8List(3 * 1024 * 1024));
      final code = 'p2pm1:${base64Url.encode(bomb).replaceAll('=', '')}';
      expect(code.length, lessThan(20000));
      expect(
          () => bob.receive(code), p2pError(P2PErrorCode.invalidConfiguration));
    });

    test('publishes outgoing packages for the UI', () async {
      final next = alice.outgoing.first;
      await alice.sendSignal('bob', signal);
      expect((await next).to, 'bob');
    });

    test('requires a session', () async {
      await alice.disconnect();
      expect(() => alice.sendSignal('bob', signal),
          p2pError(P2PErrorCode.signalingFailure));
    });
  });

  group('RelayHub', () {
    test('routes direct and broadcast signals between local peers', () {
      final hub = RelayHub();
      final seenByB = <String>[];
      final seenByC = <String>[];
      expect(hub.registerLocal('R', 'a', (String f, Map<String, dynamic> d) {}),
          isTrue);
      expect(
          hub.registerLocal(
              'R',
              'b',
              (String f, Map<String, dynamic> d) =>
                  seenByB.add('$f:${d['x']}')),
          isTrue);
      expect(
          hub.registerLocal(
              'R',
              'c',
              (String f, Map<String, dynamic> d) =>
                  seenByC.add('$f:${d['x']}')),
          isTrue);
      hub.route('R', 'a', 'b', <String, dynamic>{'x': 1});
      hub.route('R', 'a', '*', <String, dynamic>{'x': 2});
      hub.route('OTHER', 'a', '*', <String, dynamic>{'x': 3});
      expect(seenByB, <String>['a:1', 'a:2']);
      expect(seenByC, <String>['a:2']);
    });

    test('refuses duplicate ids and enforces the room size', () {
      final hub = RelayHub(maxPeersPerRoom: 2);
      void noop(String f, Map<String, dynamic> d) {}
      expect(hub.registerLocal('R', 'a', noop), isTrue);
      expect(hub.registerLocal('R', 'a', noop), isFalse);
      expect(hub.registerLocal('R', 'b', noop), isTrue);
      expect(hub.registerLocal('R', 'c', noop), isFalse);
      hub.unregister('R', 'b');
      expect(hub.registerLocal('R', 'c', noop), isTrue);
    });
  });

  group('WebSocketSignalingAdapter against a real relay', () {
    late HttpServer server;
    late RelayHub hub;

    setUp(() async {
      hub = RelayHub();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((HttpRequest request) async {
        hub.serve(await WebSocketTransformer.upgrade(request));
      });
    });

    tearDown(() async {
      hub.closeAll();
      await server.close(force: true);
    });

    test('delivers directed and broadcast signals', () async {
      final uri = Uri.parse('ws://127.0.0.1:${server.port}/');
      final a = WebSocketSignalingAdapter(uri);
      final b = WebSocketSignalingAdapter(uri);
      final c = WebSocketSignalingAdapter(uri);
      await a.connect(session('a'));
      await b.connect(session('b'));
      await c.connect(session('c'));
      final onB = b.messages.take(2).toList();
      final onC = c.messages.take(1).toList();
      await a.sendSignal('b', <String, dynamic>{'n': 1});
      await a.sendSignal(
          SignalingAdapter.broadcastTarget, <String, dynamic>{'n': 2});
      final receivedByB = await onB.timeout(const Duration(seconds: 5));
      final receivedByC = await onC.timeout(const Duration(seconds: 5));
      expect(
          receivedByB.map((SignalingMessage m) => m.signal['n']), <int>[1, 2]);
      expect(receivedByB.first.senderId, 'a');
      expect(receivedByC.single.signal['n'], 2);
      await Future.wait<void>(
          <Future<void>>[a.disconnect(), b.disconnect(), c.disconnect()]);
    });

    test('refuses a duplicate participant id', () async {
      final uri = Uri.parse('ws://127.0.0.1:${server.port}/');
      final first = WebSocketSignalingAdapter(uri);
      final second = WebSocketSignalingAdapter(uri);
      await first.connect(session('same'));
      await expectLater(second.connect(session('same')),
          p2pError(P2PErrorCode.signalingFailure));
      await first.disconnect();
    });

    test('reports an unreachable server', () async {
      final adapter = WebSocketSignalingAdapter(Uri.parse('ws://127.0.0.1:1/'),
          connectTimeout: const Duration(seconds: 2));
      await expectLater(adapter.connect(session('x')),
          p2pError(P2PErrorCode.signalingFailure));
    });

    test('rejects non-websocket schemes', () async {
      final adapter =
          WebSocketSignalingAdapter(Uri.parse('http://example.org/'));
      await expectLater(adapter.connect(session('x')),
          p2pError(P2PErrorCode.invalidConfiguration));
    });
  });

  group('LocalNetworkSignalingAdapter on loopback', () {
    test('host and client exchange signals using invitation hints', () async {
      final host = LocalNetworkSignalingAdapter();
      final client = LocalNetworkSignalingAdapter();
      await host.connect(session('host', host: true));
      final lan = host.invitationHints['lan'] as Map<String, dynamic>;
      final hints = <String, dynamic>{
        'lan': <String, dynamic>{
          'a': <String>['127.0.0.1'],
          'p': lan['p'],
        }
      };
      await client.connect(session('guest', hints: hints));
      final onHost = host.messages.first;
      final onGuest = client.messages.first;
      await client.sendSignal('host', <String, dynamic>{'hello': 1});
      await host.sendSignal('guest', <String, dynamic>{'welcome': 2});
      expect((await onHost.timeout(const Duration(seconds: 5))).signal['hello'],
          1);
      expect(
          (await onGuest.timeout(const Duration(seconds: 5))).signal['welcome'],
          2);
      await client.disconnect();
      await host.disconnect();
    });
  });

  group('LocalNetworkSignalingAdapter (browser variant)', () {
    test('cannot host a room', () async {
      await expectLater(
          browser.LocalNetworkSignalingAdapter()
              .connect(session('host', host: true)),
          p2pError(P2PErrorCode.unsupported));
    });

    test('cannot discover rooms without addresses in the invitation', () async {
      await expectLater(
          browser.LocalNetworkSignalingAdapter().connect(session('guest')),
          p2pError(P2PErrorCode.unsupported));
    });

    test('joins a native host using the addresses of the invitation', () async {
      final host = LocalNetworkSignalingAdapter();
      final guest = browser.LocalNetworkSignalingAdapter();
      await host.connect(session('host', host: true));
      final lan = host.invitationHints['lan'] as Map<String, dynamic>;
      final hints = <String, dynamic>{
        'lan': <String, dynamic>{
          'a': <String>['127.0.0.1'],
          'p': lan['p'],
        }
      };
      await guest.connect(session('guest', hints: hints));
      final onHost = host.messages.first;
      final onGuest = guest.messages.first;
      await guest.sendSignal('host', <String, dynamic>{'from': 'browser'});
      await host.sendSignal('guest', <String, dynamic>{'to': 'browser'});
      expect((await onHost.timeout(const Duration(seconds: 5))).signal['from'],
          'browser');
      expect((await onGuest.timeout(const Duration(seconds: 5))).signal['to'],
          'browser');
      await guest.disconnect();
      await host.disconnect();
    });

    test('browsers cannot send WebSocket headers, so they are rejected', () {
      expect(
          () => browser_ws.openWebSocket(Uri.parse('wss://relay.example/'),
              headers: <String, dynamic>{'Authorization': 'x'}),
          p2pError(P2PErrorCode.unsupported));
    });
  });
}
