import 'dart:math';

import 'package:bip340/bip340.dart' as bip340;
import 'package:nostr_core_dart/nostr.dart' show Nip19;

import '../errors/p2p_exception.dart';
import '../signaling/nostr/nostr_crypto.dart';

/// A Nostr identity used for chat. The private key never leaves the device
/// unless the app exports it; this package stores nothing by itself.
final class ChatIdentity {
  ChatIdentity._(this.privateKey, this.publicKey);

  /// Creates a fresh random identity.
  factory ChatIdentity.generate([Random? random]) =>
      ChatIdentity.fromPrivateKey(randomHex(32, random ?? Random.secure()));

  /// Restores an identity from a 64-character hex key or an `nsec1…` string.
  factory ChatIdentity.fromPrivateKey(String key) {
    var hex = key.trim().toLowerCase();
    if (hex.startsWith('nsec1')) hex = Nip19.decodePrivkey(hex);
    if (!_hex64.hasMatch(hex)) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'A private key must be 64 hex characters or an nsec string');
    }
    return ChatIdentity._(hex, bip340.getPublicKey(hex));
  }

  static final RegExp _hex64 = RegExp(r'^[0-9a-f]{64}$');

  /// 32-byte private key, hex. Handle with care.
  final String privateKey;

  /// 32-byte x-only public key, hex.
  final String publicKey;

  /// `npub1…` form of [publicKey].
  String get npub => Nip19.encodePubkey(publicKey) as String;

  /// Signer for relay authentication (NIP-42).
  NostrSigner get signer => Bip340Signer.fromPrivateKey(privateKey);

  /// Accepts hex or `npub1…` and returns hex; throws on anything else.
  static String normalizePublicKey(String input) {
    final value = input.trim().toLowerCase();
    if (_hex64.hasMatch(value)) return value;
    if (value.startsWith('npub1')) {
      final hex = Nip19.decodePubkey(value);
      if (_hex64.hasMatch(hex)) return hex;
    }
    throw P2PException(
        P2PErrorCode.invalidConfiguration, 'Not a public key: $input');
  }
}
