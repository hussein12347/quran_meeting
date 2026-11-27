import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;

/// Symmetric key derived from a room secret (invitation token or password).
final class RoomKey {
  RoomKey._(this._bytes);

  final Uint8List _bytes;

  /// Iterations used for human-chosen passwords.
  static const int passwordIterations = 20000;

  /// Iterations used for random invitation tokens.
  static const int tokenIterations = 1;

  /// Derives a key with PBKDF2-HMAC-SHA256, salted with the room identifier.
  factory RoomKey.derive(String secret, String roomId, {required int iterations}) {
    final salt = utf8.encode('p2p_rooms:v1:$roomId');
    return RoomKey._(
        pbkdf2(Uint8List.fromList(utf8.encode(secret)), Uint8List.fromList(salt),
            iterations, 32));
  }

  /// Like [RoomKey.derive] but runs expensive derivations in a background
  /// isolate (inline on the web, which has no isolates).
  static Future<RoomKey> deriveAsync(String secret, String roomId,
      {required int iterations}) async {
    if (iterations <= 1000) {
      return RoomKey.derive(secret, roomId, iterations: iterations);
    }
    final salt = Uint8List.fromList(utf8.encode('p2p_rooms:v1:$roomId'));
    final password = Uint8List.fromList(utf8.encode(secret));
    final bytes = await compute(_derive, _DeriveArgs(password, salt, iterations));
    return RoomKey._(bytes);
  }

  /// Creates a key from raw bytes (used by tests).
  factory RoomKey.fromBytes(Uint8List bytes) => RoomKey._(Uint8List.fromList(bytes));

  /// Returns the HMAC-SHA256 of [message].
  Uint8List mac(List<int> message) =>
      Uint8List.fromList(Hmac(sha256, _bytes).convert(message).bytes);
}

final class _DeriveArgs {
  const _DeriveArgs(this.password, this.salt, this.iterations);

  final Uint8List password;
  final Uint8List salt;
  final int iterations;
}

Uint8List _derive(_DeriveArgs args) =>
    pbkdf2(args.password, args.salt, args.iterations, 32);

/// PBKDF2 with HMAC-SHA256 (RFC 8018).
Uint8List pbkdf2(
  Uint8List password,
  Uint8List salt,
  int iterations,
  int length,
) {
  final hmac = Hmac(sha256, password);
  final blocks = (length + 31) ~/ 32;
  final output = BytesBuilder(copy: false);
  for (var block = 1; block <= blocks; block++) {
    final blockSalt = Uint8List(salt.length + 4)..setAll(0, salt);
    ByteData.sublistView(blockSalt).setUint32(salt.length, block);
    var u = Uint8List.fromList(hmac.convert(blockSalt).bytes);
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = Uint8List.fromList(hmac.convert(u).bytes);
      for (var j = 0; j < t.length; j++) {
        t[j] ^= u[j];
      }
    }
    output.add(t);
  }
  return Uint8List.sublistView(output.toBytes(), 0, length);
}
