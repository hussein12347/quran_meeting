import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Current wire protocol version for meeting signaling envelopes.
const int kSignalingProtocolVersion = 1;

/// Supported signaling message types.
enum SignalingMessageType {
  hello('hello'),
  join('join'),
  roster('roster'),
  offer('offer'),
  answer('answer'),
  ice('ice'),
  renegotiate('renegotiate'),
  presence('presence'),
  leave('leave'),
  ping('ping'),
  pong('pong'),
  error('error');

  const SignalingMessageType(this.wireName);

  /// Wire string value for `"type"`.
  final String wireName;

  /// Parses a wire string into [SignalingMessageType], or null if unknown.
  static SignalingMessageType? tryParse(String? raw) {
    if (raw == null) return null;
    for (final value in values) {
      if (value.wireName == raw) return value;
    }
    return null;
  }
}

/// Sealed base class for versioned signaling envelopes (`v: 1`).
///
/// Wire format:
/// `{ "v": 1, "type": "...", "room": "...", "from": "<id>", "to": "<id|null>", "seq": 42, "ts": 1700000000000, "data": { } }`
sealed class SignalingEnvelope {
  const SignalingEnvelope({
    required this.version,
    required this.type,
    required this.room,
    required this.from,
    this.to,
    required this.seq,
    required this.ts,
    this.data = const <String, dynamic>{},
  });

  /// Protocol version (`1`).
  final int version;

  /// Envelope message type.
  final SignalingMessageType type;

  /// Case-insensitive room code.
  final String room;

  /// Sender participant ID.
  final String from;

  /// Target participant ID, or `null` for room broadcast / server.
  final String? to;

  /// Monotonically increasing sequence number per sender.
  final int seq;

  /// Unix epoch milliseconds timestamp.
  final int ts;

  /// Type-specific JSON payload.
  final Map<String, dynamic> data;

  /// Encodes this envelope as a JSON map.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'v': version,
        'type': type.wireName,
        'room': room,
        'from': from,
        'to': to,
        'seq': seq,
        'ts': ts,
        'data': data,
      };

  /// Encodes this envelope as a JSON string.
  String encode() => jsonEncode(toJson());
}

/// Client resume / handshake message carrying an optional `resumeToken`.
final class HelloEnvelope extends SignalingEnvelope {
  const HelloEnvelope({
    super.version = kSignalingProtocolVersion,
    required super.room,
    required super.from,
    super.to,
    required super.seq,
    required super.ts,
    super.data,
  }) : super(type: SignalingMessageType.hello);

  String? get resumeToken => data['resumeToken'] as String?;
}

/// Room join request carrying a short-lived `token` and optional display name.
final class JoinEnvelope extends SignalingEnvelope {
  const JoinEnvelope({
    super.version = kSignalingProtocolVersion,
    required super.room,
    required super.from,
    super.to,
    required super.seq,
    required super.ts,
    super.data,
  }) : super(type: SignalingMessageType.join);

  String? get joinToken => data['token'] as String?;
  String? get displayName => data['displayName'] as String?;
}

/// Authoritative room roster pushed by the signaling server.
final class RosterEnvelope extends SignalingEnvelope {
  const RosterEnvelope({
    super.version = kSignalingProtocolVersion,
    required super.room,
    required super.from,
    super.to,
    required super.seq,
    required super.ts,
    super.data,
  }) : super(type: SignalingMessageType.roster);

  List<String> get participants {
    final raw = data['participants'];
    if (raw is! List) return const <String>[];
    return raw.whereType<String>().toList(growable: false);
  }

  String? get resumeToken => data['resumeToken'] as String?;
}

/// WebRTC SDP offer envelope.
final class OfferEnvelope extends SignalingEnvelope {
  const OfferEnvelope({
    super.version = kSignalingProtocolVersion,
    required super.room,
    required super.from,
    required String super.to,
    required super.seq,
    required super.ts,
    required super.data,
  }) : super(type: SignalingMessageType.offer);

  String get sdp => (data['sdp'] as String?) ?? '';
}

/// WebRTC SDP answer envelope.
final class AnswerEnvelope extends SignalingEnvelope {
  const AnswerEnvelope({
    super.version = kSignalingProtocolVersion,
    required super.room,
    required super.from,
    required String super.to,
    required super.seq,
    required super.ts,
    required super.data,
  }) : super(type: SignalingMessageType.answer);

  String get sdp => (data['sdp'] as String?) ?? '';
}

/// Trickle ICE candidate envelope.
final class IceEnvelope extends SignalingEnvelope {
  const IceEnvelope({
    super.version = kSignalingProtocolVersion,
    required super.room,
    required super.from,
    required String super.to,
    required super.seq,
    required super.ts,
    required super.data,
  }) : super(type: SignalingMessageType.ice);

  String get candidate => (data['candidate'] as String?) ?? '';
  String? get sdpMid => data['sdpMid'] as String?;
  int? get sdpMLineIndex => (data['sdpMLineIndex'] as num?)?.toInt();
}

/// Request sent by a non-initiator asking the initiator to create a new offer.
final class RenegotiateEnvelope extends SignalingEnvelope {
  const RenegotiateEnvelope({
    super.version = kSignalingProtocolVersion,
    required super.room,
    required super.from,
    required String super.to,
    required super.seq,
    required super.ts,
    super.data,
  }) : super(type: SignalingMessageType.renegotiate);
}

/// Participant presence / media-state announcement.
final class PresenceEnvelope extends SignalingEnvelope {
  const PresenceEnvelope({
    super.version = kSignalingProtocolVersion,
    required super.room,
    required super.from,
    super.to,
    required super.seq,
    required super.ts,
    super.data,
  }) : super(type: SignalingMessageType.presence);
}

/// Explicit participant leave notification.
final class LeaveEnvelope extends SignalingEnvelope {
  const LeaveEnvelope({
    super.version = kSignalingProtocolVersion,
    required super.room,
    required super.from,
    super.to,
    required super.seq,
    required super.ts,
    super.data,
  }) : super(type: SignalingMessageType.leave);
}

/// Heartbeat ping envelope.
final class PingEnvelope extends SignalingEnvelope {
  const PingEnvelope({
    super.version = kSignalingProtocolVersion,
    required super.room,
    required super.from,
    super.to,
    required super.seq,
    required super.ts,
    super.data,
  }) : super(type: SignalingMessageType.ping);
}

/// Heartbeat pong envelope.
final class PongEnvelope extends SignalingEnvelope {
  const PongEnvelope({
    super.version = kSignalingProtocolVersion,
    required super.room,
    required super.from,
    super.to,
    required super.seq,
    required super.ts,
    super.data,
  }) : super(type: SignalingMessageType.pong);
}

/// Server or peer error envelope.
final class ErrorEnvelope extends SignalingEnvelope {
  const ErrorEnvelope({
    super.version = kSignalingProtocolVersion,
    required super.room,
    required super.from,
    super.to,
    required super.seq,
    required super.ts,
    super.data,
  }) : super(type: SignalingMessageType.error);

  String get code => (data['code'] as String?) ?? 'unknown';
  String get message => (data['message'] as String?) ?? '';
}

/// Codec for encoding/decoding [SignalingEnvelope]s and generating room codes.
abstract final class SignalingCodec {
  static const String _base32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  /// Generates a 128-bit cryptographically random case-insensitive base32 room code
  /// (26 characters, grouped optionally by callers, never sequential).
  static String generateRoomCode({Random? random}) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final out = StringBuffer();
    var buffer = 0;
    var bitsLeft = 0;
    for (final b in bytes) {
      buffer = (buffer << 8) | b;
      bitsLeft += 8;
      while (bitsLeft >= 5) {
        out.write(_base32Alphabet[(buffer >> (bitsLeft - 5)) & 0x1F]);
        bitsLeft -= 5;
      }
    }
    if (bitsLeft > 0) {
      out.write(_base32Alphabet[(buffer << (5 - bitsLeft)) & 0x1F]);
    }
    return out.toString();
  }

  /// Normalizes a case-insensitive room code to uppercase without whitespace/dashes.
  static String normalizeRoomCode(String roomCode) =>
      roomCode.replaceAll(RegExp(r'[\s-]+'), '').toUpperCase();

  /// Derives a deterministic topic hash for `(appId, roomCode)`.
  static String deriveTopicHash(String appId, String roomCode) {
    final normalized = normalizeRoomCode(roomCode);
    return sha256.convert(utf8.encode('$appId:$normalized')).toString();
  }

  /// Decodes a JSON string into a [SignalingEnvelope].
  /// Throws [FormatException] on malformed JSON, unsupported version, or missing fields.
  static SignalingEnvelope decode(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Signaling frame must be a JSON object');
    }
    return fromJson(decoded);
  }

  /// Decodes a JSON map into a [SignalingEnvelope].
  static SignalingEnvelope fromJson(Map<String, dynamic> map) {
    final version = (map['v'] as num?)?.toInt();
    if (version != kSignalingProtocolVersion) {
      throw FormatException('Unsupported signaling version: $version');
    }
    final type = SignalingMessageType.tryParse(map['type'] as String?);
    if (type == null) {
      throw FormatException('Unknown signaling message type: ${map['type']}');
    }
    final room = map['room'] as String?;
    final from = map['from'] as String?;
    final seq = (map['seq'] as num?)?.toInt();
    final ts = (map['ts'] as num?)?.toInt();
    if (room == null ||
        room.isEmpty ||
        from == null ||
        from.isEmpty ||
        seq == null ||
        seq < 0 ||
        ts == null) {
      throw const FormatException('Signaling envelope is missing required fields');
    }
    final to = map['to'] as String?;
    final rawData = map['data'];
    final data = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : const <String, dynamic>{};

    return switch (type) {
      SignalingMessageType.hello => HelloEnvelope(
          version: version!,
          room: room,
          from: from,
          to: to,
          seq: seq,
          ts: ts,
          data: data,
        ),
      SignalingMessageType.join => JoinEnvelope(
          version: version!,
          room: room,
          from: from,
          to: to,
          seq: seq,
          ts: ts,
          data: data,
        ),
      SignalingMessageType.roster => RosterEnvelope(
          version: version!,
          room: room,
          from: from,
          to: to,
          seq: seq,
          ts: ts,
          data: data,
        ),
      SignalingMessageType.offer => OfferEnvelope(
          version: version!,
          room: room,
          from: from,
          to: _requireTarget(type, to),
          seq: seq,
          ts: ts,
          data: data,
        ),
      SignalingMessageType.answer => AnswerEnvelope(
          version: version!,
          room: room,
          from: from,
          to: _requireTarget(type, to),
          seq: seq,
          ts: ts,
          data: data,
        ),
      SignalingMessageType.ice => IceEnvelope(
          version: version!,
          room: room,
          from: from,
          to: _requireTarget(type, to),
          seq: seq,
          ts: ts,
          data: data,
        ),
      SignalingMessageType.renegotiate => RenegotiateEnvelope(
          version: version!,
          room: room,
          from: from,
          to: _requireTarget(type, to),
          seq: seq,
          ts: ts,
          data: data,
        ),
      SignalingMessageType.presence => PresenceEnvelope(
          version: version!,
          room: room,
          from: from,
          to: to,
          seq: seq,
          ts: ts,
          data: data,
        ),
      SignalingMessageType.leave => LeaveEnvelope(
          version: version!,
          room: room,
          from: from,
          to: to,
          seq: seq,
          ts: ts,
          data: data,
        ),
      SignalingMessageType.ping => PingEnvelope(
          version: version!,
          room: room,
          from: from,
          to: to,
          seq: seq,
          ts: ts,
          data: data,
        ),
      SignalingMessageType.pong => PongEnvelope(
          version: version!,
          room: room,
          from: from,
          to: to,
          seq: seq,
          ts: ts,
          data: data,
        ),
      SignalingMessageType.error => ErrorEnvelope(
          version: version!,
          room: room,
          from: from,
          to: to,
          seq: seq,
          ts: ts,
          data: data,
        ),
    };
  }

  static String _requireTarget(SignalingMessageType type, String? to) {
    if (to == null || to.isEmpty) {
      throw FormatException('${type.wireName} requires a non-empty "to" peer ID');
    }
    return to;
  }
}

