import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Identifier and token generation backed by a cryptographically secure RNG.
final class SecureIds {
  SecureIds._();

  static const String _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// Returns [length] random bytes.
  static Uint8List randomBytes(int length, {Random? random}) {
    final rng = random ?? Random.secure();
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = rng.nextInt(256);
    }
    return bytes;
  }

  /// Returns [length] random Crockford base32 characters.
  static String base32(int length, {Random? random}) {
    final rng = random ?? Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      buffer.write(_alphabet[rng.nextInt(32)]);
    }
    return buffer.toString();
  }

  /// Room identifier with 60 bits of entropy, formatted `XXXX-XXXX-XXXX`.
  static String roomId({Random? random}) {
    final raw = base32(12, random: random);
    return '${raw.substring(0, 4)}-${raw.substring(4, 8)}-${raw.substring(8)}';
  }

  /// Participant identifier with 130 bits of entropy.
  static String participantId({Random? random}) => base32(26, random: random);

  /// Invitation secret with 128 bits of entropy (URL-safe base64, no padding).
  static String token({Random? random}) =>
      base64Url.encode(randomBytes(16, random: random)).replaceAll('=', '');

  /// Signal nonce with 96 bits of entropy.
  static String nonce({Random? random}) =>
      base64Url.encode(randomBytes(12, random: random)).replaceAll('=', '');

  /// Canonical form of a room identifier.
  static String normalizeRoomId(String id) => id.trim().toUpperCase();

  /// Whether [id] is a syntactically valid room identifier.
  static bool isValidRoomId(String id) =>
      RegExp(r'^[A-Z0-9][A-Z0-9_-]{2,63}$').hasMatch(id);
}
