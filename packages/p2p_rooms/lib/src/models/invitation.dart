import 'dart:convert';

import '../errors/p2p_exception.dart';

/// Everything a joiner needs to reach and authenticate against a room.
///
/// The encoded form is suitable for a QR code or a link. If it contains
/// [token], anyone who sees it can join: treat it as a credential.
final class Invitation {
  /// Creates an invitation.
  const Invitation({
    required this.roomId,
    required this.hostId,
    this.token,
    this.requiresPassword = false,
    this.approvalSeconds,
    this.hints = const <String, dynamic>{},
  });

  /// Room identifier.
  final String roomId;

  /// Participant identifier of the host that issued the invitation.
  final String hostId;

  /// Random 128-bit secret, absent when the room uses a password.
  final String? token;

  /// Whether the joiner must supply the room password.
  final bool requiresPassword;

  /// Seconds the host may take to approve a join request, when the room
  /// requires approval (the joiner waits that long).
  final int? approvalSeconds;

  /// Adapter-specific connection hints (for example LAN addresses).
  final Map<String, dynamic> hints;

  static const String _prefix = 'p2pr1.';

  /// Compact URL-safe text form.
  String encode() {
    final json = jsonEncode(<String, dynamic>{
      'r': roomId,
      'h': hostId,
      if (token != null) 't': token,
      if (requiresPassword) 'p': true,
      if (approvalSeconds != null) 'a': approvalSeconds,
      if (hints.isNotEmpty) 'x': hints,
    });
    return _prefix + base64Url.encode(utf8.encode(json)).replaceAll('=', '');
  }

  /// Parses the output of [encode].
  factory Invitation.parse(String text) {
    final trimmed = text.trim();
    if (!trimmed.startsWith(_prefix)) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'Not a p2p_rooms invitation');
    }
    try {
      final payload = trimmed.substring(_prefix.length);
      final padded = payload.padRight((payload.length + 3) ~/ 4 * 4, '=');
      final map = jsonDecode(utf8.decode(base64Url.decode(padded)));
      if (map is! Map) throw const FormatException('not an object');
      final roomId = map['r'];
      final hostId = map['h'];
      final token = map['t'];
      final hints = map['x'];
      if (roomId is! String || hostId is! String) {
        throw const FormatException('missing fields');
      }
      return Invitation(
        roomId: roomId,
        hostId: hostId,
        token: token is String ? token : null,
        requiresPassword: map['p'] == true,
        approvalSeconds: map['a'] is int &&
                (map['a'] as int) >= 5 &&
                (map['a'] as int) <= 600
            ? map['a'] as int
            : null,
        hints: hints is Map
            ? Map<String, dynamic>.from(hints)
            : const <String, dynamic>{},
      );
    } on P2PException {
      rethrow;
    } catch (error) {
      throw P2PException(
          P2PErrorCode.invalidConfiguration, 'Malformed invitation',
          cause: error);
    }
  }
}
