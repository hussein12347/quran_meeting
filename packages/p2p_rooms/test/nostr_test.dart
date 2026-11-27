import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:p2p_rooms/src/signaling/nostr/nostr_crypto.dart';
import 'package:p2p_rooms/src/signaling/nostr/nostr_event.dart';

// Unit tests of Nostr building blocks. No relay is contacted; a real relay
// has never been exercised by this package.
void main() {
  final secret = Uint8List.fromList(List<int>.generate(32, (int i) => i));

  test('cipher round-trips and rejects other rooms and tampering', () async {
    final a = AesGcmNostrCipher(secret, 'room1');
    final b = AesGcmNostrCipher(secret, 'room2');
    final sealed = await a.encrypt('hello');
    expect(await a.decrypt(sealed), 'hello');
    expect(await b.decrypt(sealed), isNull);
    final raw = base64Decode(sealed)..[20] ^= 1;
    expect(await a.decrypt(base64Encode(raw)), isNull);
    expect(await a.decrypt('not base64!'), isNull);
  });

  test('room tag depends on secret, room and epoch', () {
    final t = nostrRoomTag(secret, 'r', 5);
    expect(t, nostrRoomTag(secret, 'r', 5));
    expect(t, isNot(nostrRoomTag(secret, 'r', 6)));
    expect(t, isNot(nostrRoomTag(secret, 'x', 5)));
    expect(t, isNot(nostrRoomTag(Uint8List(32), 'r', 5)));
  });

  test('event id is verified', () {
    final tags = <List<String>>[<String>['t', 'x']];
    final id = computeNostrEventId(
        pubkey: 'p', createdAt: 1, kind: 20000, tags: tags, content: 'c');
    final good = NostrEvent(
        id: id, pubkey: 'p', createdAt: 1, kind: 20000, tags: tags, content: 'c', sig: 's');
    expect(good.hasValidId, isTrue);
    final bad = NostrEvent(
        id: id, pubkey: 'p', createdAt: 1, kind: 20000, tags: tags, content: 'd', sig: 's');
    expect(bad.hasValidId, isFalse);
    expect(NostrEvent.tryParse(<String, dynamic>{'id': 1}), isNull);
  });

  test('signature round-trip', () async {
    final signer = Bip340Signer.random();
    final id = computeNostrEventId(
        pubkey: signer.publicKey, createdAt: 1, kind: 20000, tags: const [], content: '');
    final sig = await signer.sign(id);
    expect(verifyNostrSignature(signer.publicKey, id, sig), isTrue);
    expect(verifyNostrSignature(signer.publicKey, '0' * 64, sig), isFalse);
  });

  test('adapter validates relays and exposes hints', () {
    expect(() => NostrSignalingAdapter(relays: const []),
        throwsA(isA<P2PException>()));
    expect(() => NostrSignalingAdapter(relays: [Uri.parse('https://x')]),
        throwsA(isA<P2PException>()));
    final adapter =
        NostrSignalingAdapter(relays: [Uri.parse('wss://relay.example')]);
    expect(adapter.invitationHints['k'], isA<String>());
    expect(adapter.invitationHints['r'], ['wss://relay.example']);
  });
}
