import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:bip340/bip340.dart' as bip340;
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' as crypt;
import 'package:flutter/foundation.dart' show compute;

/// Signs Nostr events. The default signer uses a fresh random key per
/// session; the key identifies nothing (all content is encrypted and signed
/// only because relays demand a valid signature).
abstract interface class NostrSigner {
  /// 32-byte x-only public key, lowercase hex.
  String get publicKey;

  /// Signs the 32-byte event id (hex) and returns the 64-byte signature (hex).
  Future<String> sign(String eventIdHex);
}

/// Encrypts the signaling content so relays cannot read it.
abstract interface class NostrCipher {
  /// Encrypts [plain] into the event content.
  Future<String> encrypt(String plain);

  /// Decrypts event content; null when it was not produced with the same key
  /// (wrong room, tampered, or foreign traffic).
  Future<String?> decrypt(String content);
}

/// Builds the cipher for a room from the shared transport secret.
typedef NostrCipherFactory = NostrCipher Function(
    Uint8List sharedSecret, String roomId);

/// BIP-340 signer with a random session key.
final class Bip340Signer implements NostrSigner {
  Bip340Signer._(this._private) : publicKey = bip340.getPublicKey(_private);

  /// Creates a signer with a fresh random key.
  factory Bip340Signer.random([Random? random]) =>
      Bip340Signer._(randomHex(32, random ?? Random.secure()));

  /// Creates a signer from an existing 32-byte private key (hex).
  factory Bip340Signer.fromPrivateKey(String privateKeyHex) =>
      Bip340Signer._(privateKeyHex);

  final String _private;

  @override
  final String publicKey;

  @override
  Future<String> sign(String eventIdHex) => compute(_signIsolate,
      _SignRequest(_private, eventIdHex, randomHex(32, Random.secure())));
}

class _SignRequest {
  const _SignRequest(this.privateKey, this.messageHex, this.auxHex);

  final String privateKey;
  final String messageHex;
  final String auxHex;
}

String _signIsolate(_SignRequest request) =>
    bip340.sign(request.privateKey, request.messageHex, request.auxHex);

/// Verifies a BIP-340 signature.
bool verifyNostrSignature(String pubkey, String idHex, String sigHex) {
  try {
    return bip340.verify(pubkey, idHex, sigHex);
  } catch (_) {
    return false;
  }
}

/// AES-256-GCM with a key derived from the shared secret and the room.
///
/// Content layout: base64(nonce(12) | ciphertext | tag(16)). The room id is
/// authenticated as associated data, so content cannot be replayed into
/// another room that happens to share a secret.
final class AesGcmNostrCipher implements NostrCipher {
  /// Derives the key from [sharedSecret] and [roomId].
  AesGcmNostrCipher(Uint8List sharedSecret, String roomId)
      : _key = crypt.SecretKey(Hmac(sha256, sharedSecret)
            .convert(utf8.encode('p2p_rooms/nostr/aes/v1|$roomId'))
            .bytes),
        _aad = utf8.encode('p2p_rooms/nostr/$roomId');

  final crypt.SecretKey _key;
  final List<int> _aad;
  final crypt.AesGcm _algorithm = crypt.AesGcm.with256bits();
  final Random _random = Random.secure();

  @override
  Future<String> encrypt(String plain) async {
    final nonce = List<int>.generate(12, (_) => _random.nextInt(256));
    final box = await _algorithm.encrypt(utf8.encode(plain),
        secretKey: _key, nonce: nonce, aad: _aad);
    return base64Encode(box.concatenation());
  }

  @override
  Future<String?> decrypt(String content) async {
    try {
      final raw = base64Decode(content);
      if (raw.length < 28) return null;
      final box = crypt.SecretBox.fromConcatenation(raw,
          nonceLength: 12, macLength: 16);
      final clear =
          await _algorithm.decrypt(box, secretKey: _key, aad: _aad);
      return utf8.decode(clear);
    } catch (_) {
      return null;
    }
  }
}

/// Room tag for [epoch]: unlinkable to the room without the shared secret,
/// and rotating every [tagEpochMinutes] so a relay cannot follow one room for
/// long.
String nostrRoomTag(Uint8List sharedSecret, String roomId, int epoch) {
  final digest = Hmac(sha256, sharedSecret)
      .convert(utf8.encode('p2p_rooms/nostr/tag/v1|$roomId|$epoch'));
  return digest.toString().substring(0, 32);
}

/// Length of one tag epoch.
const int tagEpochMinutes = 15;

/// Epoch number for [now].
int nostrEpoch(DateTime now) =>
    now.millisecondsSinceEpoch ~/ (tagEpochMinutes * 60 * 1000);

/// Lowercase hex of [count] random bytes.
String randomHex(int count, Random random) {
  final buffer = StringBuffer();
  for (var i = 0; i < count; i++) {
    buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}
