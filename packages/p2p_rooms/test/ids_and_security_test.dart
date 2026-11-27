import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/src/security/room_key.dart';
import 'package:p2p_rooms/src/security/secure_ids.dart';
import 'package:p2p_rooms/src/security/signal_authenticator.dart';

void main() {
  group('SecureIds', () {
    test('room id has the documented format and is valid', () {
      final id = SecureIds.roomId();
      expect(id, matches(RegExp(r'^[0-9A-Z]{4}-[0-9A-Z]{4}-[0-9A-Z]{4}$')));
      expect(SecureIds.isValidRoomId(id), isTrue);
    });

    test('ids are unique across many generations', () {
      final rooms = <String>{for (var i = 0; i < 2000; i++) SecureIds.roomId()};
      final peers = <String>{
        for (var i = 0; i < 2000; i++) SecureIds.participantId()
      };
      expect(rooms.length, 2000);
      expect(peers.length, 2000);
      expect(peers.first.length, 26);
    });

    test('alphabet excludes ambiguous characters', () {
      final sample = List<String>.generate(200, (_) => SecureIds.base32(32)).join();
      expect(sample, isNot(contains(RegExp('[ILOU]'))));
    });

    test('tokens carry 128 bits and no padding', () {
      final token = SecureIds.token();
      expect(token.length, 22);
      expect(token, isNot(contains('=')));
    });

    test('room id validation', () {
      expect(SecureIds.isValidRoomId('ROOM-123'), isTrue);
      expect(SecureIds.isValidRoomId('ab'), isFalse);
      expect(SecureIds.isValidRoomId('has space'), isFalse);
      expect(SecureIds.normalizeRoomId(' room-123 '), 'ROOM-123');
    });
  });

  group('PBKDF2-HMAC-SHA256', () {
    String hex(Uint8List bytes) =>
        bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
    Uint8List u(String s) => Uint8List.fromList(utf8.encode(s));

    test('matches published test vectors', () {
      expect(hex(pbkdf2(u('password'), u('salt'), 1, 32)),
          '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b');
      expect(hex(pbkdf2(u('password'), u('salt'), 2, 32)),
          'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43');
      expect(hex(pbkdf2(u('password'), u('salt'), 4096, 32)),
          'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a');
    });

    test('derived keys depend on room id and secret', () {
      final a = RoomKey.derive('secret', 'ROOM-A', iterations: 1).mac(<int>[1]);
      final b = RoomKey.derive('secret', 'ROOM-B', iterations: 1).mac(<int>[1]);
      final c = RoomKey.derive('other', 'ROOM-A', iterations: 1).mac(<int>[1]);
      expect(a, isNot(equals(b)));
      expect(a, isNot(equals(c)));
    });
  });

  group('SignalAuthenticator', () {
    late DateTime now;
    SignalAuthenticator make({String room = 'ROOM-1', String secret = 's3cret'}) =>
        SignalAuthenticator(
          roomId: room,
          key: RoomKey.derive(secret, room, iterations: 1),
          maxAge: const Duration(minutes: 5),
          clock: () => now,
        );

    setUp(() => now = DateTime.utc(2026, 1, 1, 12));

    Map<String, dynamic> sealed(SignalAuthenticator a) => a.seal(
          from: 'alice',
          to: 'bob',
          kind: SignalKind.offer,
          body: <String, dynamic>{'sdp': 'v=0', 'g': 1},
        );

    test('accepts a fresh envelope and exposes its content', () {
      final auth = make();
      final result = make().open(sealed(auth));
      expect(result, isNotNull);
      expect(result!.from, 'alice');
      expect(result.to, 'bob');
      expect(result.kind, SignalKind.offer);
      expect(result.body['sdp'], 'v=0');
    });

    test('survives a JSON round trip with reordered keys', () {
      final envelope = sealed(make());
      final reordered = Map<String, dynamic>.fromEntries(
          envelope.entries.toList().reversed);
      final decoded = jsonDecode(jsonEncode(reordered));
      expect(make().open(decoded), isNotNull);
    });

    test('rejects tampering with any covered field', () {
      for (final field in <String, Object>{
        'f': 'mallory',
        't': 'carol',
        'k': 'answer',
        'ts': 1,
        'n': 'other',
        'r': 'ROOM-2',
      }.entries) {
        final envelope = sealed(make())..[field.key] = field.value;
        expect(make().open(envelope), isNull, reason: 'field ${field.key}');
      }
      final bodyTampered = sealed(make());
      (bodyTampered['b'] as Map<String, dynamic>)['sdp'] = 'evil';
      expect(make().open(bodyTampered), isNull);
    });

    test('rejects a different secret or room', () {
      final envelope = sealed(make());
      expect(make(secret: 'wrong').open(envelope), isNull);
      expect(make(room: 'ROOM-2').open(envelope), isNull);
    });

    test('rejects replays', () {
      final receiver = make();
      final envelope = sealed(make());
      expect(receiver.open(envelope), isNotNull);
      expect(receiver.open(envelope), isNull);
      expect(receiver.rejected, 1);
    });

    test('rejects stale and future-dated envelopes', () {
      final envelope = sealed(make());
      now = now.add(const Duration(minutes: 6));
      expect(make().open(envelope), isNull);
      now = DateTime.utc(2026, 1, 1, 11);
      expect(make().open(envelope), isNull);
    });

    test('rejects malformed input without throwing', () {
      final auth = make();
      expect(auth.open(null), isNull);
      expect(auth.open('text'), isNull);
      expect(auth.open(<String, dynamic>{'v': 2}), isNull);
      expect(auth.open(<String, dynamic>{}), isNull);
    });

    test('forgotten nonces stay bounded', () {
      final sender = make();
      final receiver = SignalAuthenticator(
        roomId: 'ROOM-1',
        key: RoomKey.derive('s3cret', 'ROOM-1', iterations: 1),
        nonceCapacity: 8,
        clock: () => now,
      );
      for (var i = 0; i < 100; i++) {
        expect(receiver.open(sealed(sender)), isNotNull);
      }
    });

    test('canonical json sorts keys recursively', () {
      expect(
        canonicalJson(<String, Object>{
          'b': 1,
          'a': <String, Object>{'z': true, 'y': <Object>[2, 1]},
        }),
        '{"a":{"y":[2,1],"z":true},"b":1}',
      );
    });
  });
}
