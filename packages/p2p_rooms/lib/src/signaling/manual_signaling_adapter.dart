import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart' show ZLibDecoder, ZLibEncoder;

import '../errors/p2p_exception.dart';
import '../security/secure_ids.dart';
import 'signaling_adapter.dart';

/// A signal prepared for hand-over to another device.
final class ManualSignalPackage {
  /// Creates a package.
  const ManualSignalPackage({
    required this.from,
    required this.to,
    required this.signal,
  });

  /// Sender participant.
  final String from;

  /// Recipient participant.
  final String to;

  /// Authenticated envelope.
  final Map<String, dynamic> signal;

  static const String _prefix = 'p2pm1:';

  /// Single-string form for copy/paste, chat or a link.
  String get code {
    final json = utf8.encode(
        jsonEncode(<String, dynamic>{'f': from, 't': to, 's': signal}));
    return _prefix +
        base64Url
            .encode(const ZLibEncoder().encodeBytes(json, level: 9))
            .replaceAll('=', '');
  }

  /// Splits [code] into parts of at most [maxChars] characters so each fits a
  /// QR code. Feed all parts, in any order, to [ManualSignalingAdapter.receive].
  List<String> qrParts({int maxChars = 900}) {
    final text = code;
    if (text.length <= maxChars) return <String>[text];
    final id = SecureIds.base32(4);
    final body = text.substring(_prefix.length);
    final sizePerPart = maxChars - 24;
    final count = (body.length + sizePerPart - 1) ~/ sizePerPart;
    return <String>[
      for (var i = 0; i < count; i++)
        'p2pm1~$id~${i + 1}~$count~'
            '${body.substring(i * sizePerPart, (i + 1) * sizePerPart > body.length ? body.length : (i + 1) * sizePerPart)}',
    ];
  }
}

/// Signaling without any network service: signals are shown as text or QR
/// codes and carried between devices by the users.
///
/// Works fully offline. Every connection setup needs one code from each side:
/// the joiner shows an offer, the host scans it and shows an answer, the
/// joiner scans the answer. Additional participants of a room connect through
/// the existing host connection, so each newcomer needs exactly one such
/// exchange with the host.
final class ManualSignalingAdapter implements SignalingAdapter {
  /// Largest accepted code, in characters.
  static const int maxCodeLength = 160 * 1024;

  final StreamController<SignalingMessage> _messages =
      StreamController<SignalingMessage>.broadcast();
  final StreamController<ManualSignalPackage> _outgoing =
      StreamController<ManualSignalPackage>.broadcast();
  final Map<String, Map<int, String>> _parts = <String, Map<int, String>>{};
  SignalingSession? _session;
  ManualSignalPackage? _latest;

  /// Signals the local side wants to deliver; show them to the user.
  Stream<ManualSignalPackage> get outgoing => _outgoing.stream;

  /// The most recent outgoing signal.
  ManualSignalPackage? get latestOutgoing => _latest;

  @override
  SignalingCapabilities get capabilities => const SignalingCapabilities(
        canReachAnyPeer: false,
        supportsBroadcast: false,
        supportsTrickleIce: false,
      );

  @override
  Map<String, dynamic> get invitationHints => const <String, dynamic>{};

  @override
  Stream<SignalingMessage> get messages => _messages.stream;

  @override
  Future<void> connect(SignalingSession session) async {
    _session = session;
    _parts.clear();
    _latest = null;
  }

  @override
  Future<void> sendSignal(String targetId, Map<String, dynamic> signal) async {
    final session = _session;
    if (session == null) {
      throw const P2PException(
          P2PErrorCode.signalingFailure, 'Signaling adapter is not connected');
    }
    final package =
        ManualSignalPackage(from: session.selfId, to: targetId, signal: signal);
    _latest = package;
    if (!_outgoing.isClosed) _outgoing.add(package);
  }

  /// Accepts a code (or one QR part) entered or scanned by the user.
  ///
  /// Returns true once a complete signal was decoded and delivered; false when
  /// more parts are needed. Throws [P2PException] for malformed input or a code
  /// addressed to somebody else.
  bool receive(String text) {
    final session = _session;
    if (session == null) {
      throw const P2PException(
          P2PErrorCode.signalingFailure, 'Signaling adapter is not connected');
    }
    final trimmed = text.trim();
    if (trimmed.length > maxCodeLength) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'Code is too long');
    }
    final String body;
    if (trimmed.startsWith('p2pm1:')) {
      body = trimmed.substring(6);
    } else if (trimmed.startsWith('p2pm1~')) {
      final assembled = _addPart(trimmed);
      if (assembled == null) return false;
      body = assembled;
    } else {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'Not a p2p_rooms signal code');
    }
    final package = _decode(body);
    if (package.to != session.selfId &&
        package.to != SignalingAdapter.broadcastTarget) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'This code is addressed to another participant');
    }
    _messages
        .add(SignalingMessage(senderId: package.from, signal: package.signal));
    return true;
  }

  String? _addPart(String text) {
    final pieces = text.split('~');
    if (pieces.length != 5) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'Malformed code part');
    }
    final id = pieces[1];
    final index = int.tryParse(pieces[2]);
    final count = int.tryParse(pieces[3]);
    if (index == null || count == null || count < 2 || count > 64 ||
        index < 1 || index > count || id.length > 8) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'Malformed code part');
    }
    final parts = _parts.putIfAbsent(id, () => <int, String>{});
    if (_parts.length > 8) _parts.remove(_parts.keys.first);
    parts[index] = pieces[4];
    if (parts.length < count) return null;
    final buffer = StringBuffer();
    for (var i = 1; i <= count; i++) {
      buffer.write(parts[i]);
    }
    _parts.remove(id);
    return buffer.toString();
  }

  ManualSignalPackage _decode(String body) {
    try {
      final padded = body.padRight((body.length + 3) ~/ 4 * 4, '=');
      final raw = const ZLibDecoder().decodeBytes(base64Url.decode(padded),
          verify: true, maxOutputSize: 256 * 1024);
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! Map) throw const FormatException('not an object');
      final from = decoded['f'];
      final to = decoded['t'];
      final signal = decoded['s'];
      if (from is! String || to is! String || signal is! Map) {
        throw const FormatException('missing fields');
      }
      return ManualSignalPackage(
          from: from, to: to, signal: Map<String, dynamic>.from(signal));
    } on P2PException {
      rethrow;
    } catch (error) {
      throw P2PException(
          P2PErrorCode.invalidConfiguration, 'Corrupted signal code',
          cause: error);
    }
  }

  @override
  Future<void> disconnect() async {
    _session = null;
    _parts.clear();
  }
}
