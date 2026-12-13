import 'dart:collection';
import 'dart:convert';

import 'room_key.dart';
import 'secure_ids.dart';

/// Kinds of signaling envelopes understood by the room protocol.
enum SignalKind {
  /// Session description offer (may carry a join request).
  offer,

  /// Session description answer.
  answer,

  /// Trickled ICE candidate.
  candidate,

  /// Host discovery request.
  hostQuery,

  /// Host discovery response.
  hostInfo,

  /// Join rejection.
  reject,

  /// The host received the join request and waits for its administrator.
  pending,

  /// The answering side of a connection lost it and asks the offering side
  /// to restart ICE now instead of waiting for its own failure detection.
  restart,
}

/// An envelope whose integrity and freshness were verified.
final class VerifiedSignal {
  /// Creates a verified signal.
  const VerifiedSignal({
    required this.from,
    required this.to,
    required this.kind,
    required this.body,
  });

  /// Claimed sender, covered by the MAC.
  final String from;

  /// Intended recipient or the broadcast marker.
  final String to;

  /// Envelope kind.
  final SignalKind kind;

  /// Kind-specific payload.
  final Map<String, dynamic> body;
}

/// Seals and opens signaling envelopes with HMAC-SHA256.
///
/// The MAC covers protocol version, room, sender, recipient, timestamp, nonce,
/// kind and body. Receivers reject envelopes outside [maxAge], with a reused
/// nonce, or addressed to another room.
final class SignalAuthenticator {
  /// Creates an authenticator for [roomId].
  SignalAuthenticator({
    required this.roomId,
    required RoomKey key,
    this.maxAge = const Duration(minutes: 10),
    this.maxFutureSkew = const Duration(minutes: 2),
    this.nonceCapacity = 4096,
    DateTime Function()? clock,
  })  : _key = key,
        _clock = clock ?? DateTime.now;

  /// Room the envelopes belong to.
  final String roomId;

  /// Maximum accepted envelope age.
  final Duration maxAge;

  /// Maximum accepted clock lead of the sender.
  final Duration maxFutureSkew;

  /// Number of remembered nonces.
  final int nonceCapacity;

  final RoomKey _key;
  final DateTime Function() _clock;
  final LinkedHashSet<String> _seen = LinkedHashSet<String>();

  /// Number of envelopes rejected so far.
  int rejected = 0;

  /// Builds an authenticated envelope.
  Map<String, dynamic> seal({
    required String from,
    required String to,
    required SignalKind kind,
    required Map<String, dynamic> body,
  }) {
    final timestamp = _clock().millisecondsSinceEpoch;
    final nonce = SecureIds.nonce();
    final mac = _mac(1, roomId, from, to, timestamp, nonce, kind.name, body);
    return <String, dynamic>{
      'v': 1,
      'r': roomId,
      'f': from,
      't': to,
      'ts': timestamp,
      'n': nonce,
      'k': kind.name,
      'b': body,
      'm': mac,
    };
  }

  /// Verifies [envelope]; returns null (and counts a rejection) on failure.
  VerifiedSignal? open(Object? envelope) {
    final result = _open(envelope);
    if (result == null) rejected++;
    return result;
  }

  VerifiedSignal? _open(Object? envelope) {
    if (envelope is! Map) return null;
    final version = envelope['v'];
    final room = envelope['r'];
    final from = envelope['f'];
    final to = envelope['t'];
    final timestamp = envelope['ts'];
    final nonce = envelope['n'];
    final kindName = envelope['k'];
    final body = envelope['b'];
    final mac = envelope['m'];
    if (version != 1 ||
        room is! String ||
        from is! String ||
        to is! String ||
        timestamp is! int ||
        nonce is! String ||
        kindName is! String ||
        body is! Map ||
        mac is! String) {
      return null;
    }
    if (room != roomId || nonce.length > 64 || from.length > 64 || to.length > 64) {
      return null;
    }
    SignalKind? kind;
    for (final candidate in SignalKind.values) {
      if (candidate.name == kindName) kind = candidate;
    }
    if (kind == null) return null;
    final typedBody = Map<String, dynamic>.from(body);
    final expected =
        _mac(1, room, from, to, timestamp, nonce, kindName, typedBody);
    if (!_constantTimeEquals(expected, mac)) return null;
    final now = _clock().millisecondsSinceEpoch;
    if (now - timestamp > maxAge.inMilliseconds ||
        timestamp - now > maxFutureSkew.inMilliseconds) {
      return null;
    }
    if (!_seen.add(nonce)) return null;
    if (_seen.length > nonceCapacity) _seen.remove(_seen.first);
    return VerifiedSignal(from: from, to: to, kind: kind, body: typedBody);
  }

  String _mac(int version, String room, String from, String to, int timestamp,
      String nonce, String kind, Map<String, dynamic> body) {
    final canonical = canonicalJson(
        <Object?>[version, room, from, to, timestamp, nonce, kind, body]);
    return base64Url.encode(_key.mac(utf8.encode(canonical))).replaceAll('=', '');
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

/// JSON encoding with lexicographically sorted object keys.
String canonicalJson(Object? value) {
  final buffer = StringBuffer();
  _writeCanonical(buffer, value);
  return buffer.toString();
}

void _writeCanonical(StringBuffer out, Object? value) {
  if (value is Map) {
    final keys = value.keys.map((Object? k) => k.toString()).toList()..sort();
    out.write('{');
    for (var i = 0; i < keys.length; i++) {
      if (i > 0) out.write(',');
      out.write(jsonEncode(keys[i]));
      out.write(':');
      _writeCanonical(out, value[keys[i]]);
    }
    out.write('}');
  } else if (value is List) {
    out.write('[');
    for (var i = 0; i < value.length; i++) {
      if (i > 0) out.write(',');
      _writeCanonical(out, value[i]);
    }
    out.write(']');
  } else {
    out.write(jsonEncode(value));
  }
}
