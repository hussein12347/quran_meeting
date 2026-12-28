import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:bip340/bip340.dart' as bip340;
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' hide Hmac;
import 'package:cryptography/dart.dart' show DartAesGcm;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/ecc/curves/secp256k1.dart';

/// How peers find each other and set up their direct links. Carries a few
/// short messages, never voice or recitation.
abstract interface class MaglisSignaling {
  /// Set by the room before [connect]. Only a `beacon` or `join_probe` can come
  /// from anybody who knows the code; whoever sent any other signal is certain.
  abstract void Function(MaglisSignal signal)? onSignal;

  /// A path to the other peers (re)opened.
  abstract void Function()? onConnected;

  /// Completes with false when nothing could be reached.
  Future<bool> connect();

  /// Sealed for [targetId], or for each of [members]. Without either, everybody
  /// who knows the code can read it, and nobody can be sure who wrote it.
  Future<void> send(
    String type, {
    String? targetId,
    Iterable<String>? members,
    Map<String, dynamic> data = const {},
  });

  /// Makes a signal that only its target can read, and that nobody else can
  /// have written. Null if there is no such person.
  Future<Uint8List?> seal(MaglisSignal signal);

  /// Null unless [from] sealed it, and for us.
  Future<MaglisSignal?> unseal(String from, Uint8List box);

  /// Whether we listen on the reserve relay, for anybody the public ones
  /// cannot reach.
  bool get hasReserve;

  /// Listens there from now on. Whoever already does will notice and answer.
  void openReserve();

  /// Reopens whatever has died without telling us.
  void check();
  void networkChanged();
  void dispose();
}

class MaglisSignal {
  final String type;
  final String senderId;
  final String? targetId;
  final Map<String, dynamic> data;

  const MaglisSignal({
    required this.type,
    required this.senderId,
    this.targetId,
    required this.data,
  });

  /// Names neither side: what carries it does.
  Map<String, dynamic> toJson() => {'t': type, 'd': data};

  factory MaglisSignal.fromJson(
    Map<String, dynamic> m, {
    required String from,
    String? to,
  }) =>
      MaglisSignal(
        type: (m['t'] as String?) ?? '',
        senderId: from,
        targetId: to,
        data: (m['d'] as Map<String, dynamic>?) ?? const {},
      );
}

/// Who we are in one meeting. The peer ID is the public half of a key made for
/// that meeting only, so nobody can speak under the ID of somebody else, even
/// if they know the code: they cannot seal in that name, nor read what is
/// sealed for it.
class MaglisIdentity {
  static final Random _rng = Random.secure();
  static final DartAesGcm _aes = DartAesGcm();
  static const int _nonceLength = 12, _macLength = 16;

  /// Strangers can make us remember only so many.
  static const int _mostSecrets = 64;

  final String roomCode;
  final String _privateKey;
  final String id;

  /// What we and one other person can both work out, and nobody else. Takes a
  /// moment, so once for each of them.
  final Map<String, Future<String?>> _secrets = {};

  MaglisIdentity(String roomCode)
      : this.saved(roomCode, MaglisCrypto.randomHex32());

  /// One that lasts longer than a meeting. [roomCode] then only names what it
  /// is for.
  MaglisIdentity.saved(this.roomCode, this._privateKey)
      : id = bip340.getPublicKey(_privateKey);

  /// What is sealed for the same person one after another completes in order.
  Future<Uint8List?> seal(String to, String clear) async {
    final key = await _keyOf(to, from: id, to: to);
    if (key == null) return null;
    return _aes
        .encryptSync(
          utf8.encode(clear),
          secretKeyData: key,
          nonce: [for (int i = 0; i < _nonceLength; i++) _rng.nextInt(256)],
        )
        .concatenation();
  }

  /// Null unless [from] sealed it, for us and in this room.
  Future<String?> unseal(String from, Uint8List box) async {
    if (box.length < _nonceLength + _macLength) return null;
    final key = await _keyOf(from, from: from, to: id);
    if (key == null) return null;
    try {
      return utf8.decode(_aes.decryptSync(
        SecretBox.fromConcatenation(
          box,
          nonceLength: _nonceLength,
          macLength: _macLength,
        ),
        secretKeyData: key,
      ));
    } catch (_) {
      return null;
    }
  }

  Future<String> signEvent(List<String> tags, String content) =>
      MaglisCrypto.signNostrEvent(
          privateKey: _privateKey, publicKey: id, tags: tags, content: content);

  /// Another one in each direction, so nothing can be sent back to its author
  /// as if the other side had written it.
  Future<SecretKeyData?> _keyOf(
    String peer, {
    required String from,
    required String to,
  }) async {
    if (peer == id) return null;
    if (_secrets.length >= _mostSecrets && !_secrets.containsKey(peer)) {
      unawaited(_secrets.remove(_secrets.keys.first));
    }
    final secret =
        await (_secrets[peer] ??= compute(_agree, (_privateKey, peer)));
    if (secret == null) return null;
    return SecretKeyData(Hmac(sha256, utf8.encode(secret))
        .convert(utf8.encode('${MaglisCrypto.version} $roomCode $from $to'))
        .bytes);
  }

  static final BigInt _prime = BigInt.parse(
      'fffffffffffffffffffffffffffffffffffffffffffffffffffffffefffffc2f',
      radix: 16);
  static final RegExp _isId = RegExp(r'^[0-9a-f]{64}$');

  /// Diffie-Hellman on the curve the IDs are made on (secp256k1). Null for an
  /// ID that is no public key.
  static String? _agree((String, String) input) {
    final (privateKey, peer) = input;
    if (!_isId.hasMatch(peer)) return null;
    final x = BigInt.parse(peer, radix: 16);
    if (x >= _prime) return null;
    final square = (x.modPow(BigInt.from(3), _prime) + BigInt.from(7)) % _prime;
    // Either root will do: both lead to the same x.
    final y = square.modPow((_prime + BigInt.one) >> 2, _prime);
    if (y.modPow(BigInt.two, _prime) != square) return null;
    final point = ECCurve_secp256k1().curve.createPoint(x, y) *
        BigInt.parse(privateKey, radix: 16);
    if (point == null || point.isInfinity) return null;
    return point.x!.toBigInteger()!.toRadixString(16).padLeft(64, '0');
  }
}

/// The time as the relays see it. They refuse messages dated more than a minute
/// back or 15 minutes ahead, and phones set by hand are often off by an hour.
abstract final class MaglisClock {
  static Duration _error = Duration.zero;

  static int get seconds => secondsAt(DateTime.now());

  /// When something happened that we noted by our own clock.
  static int secondsAt(DateTime own) =>
      own.add(_error).millisecondsSinceEpoch ~/ 1000;

  @visibleForTesting
  static void resetForTesting() => _error = Duration.zero;

  /// Whether a relay refused a message because of its date.
  static bool isBlamedIn(String reason) =>
      reason.contains('expired') ||
      reason.contains('created_at') ||
      reason.contains('too late');

  /// Reads the time from the [relay] itself. False if it did not tell.
  static Future<bool> readFrom(Uri relay) async {
    try {
      final response = await http
          .head(relay.replace(scheme: relay.scheme.replaceFirst('ws', 'http')))
          .timeout(const Duration(seconds: 4));
      _error = HttpDate.parse(response.headers['date']!)
          .difference(DateTime.now());
      return true;
    } catch (_) {
      return false;
    }
  }
}

class MaglisCrypto {
  /// Apps that cannot understand each other's packets must never meet: change
  /// this whenever they change incompatibly.
  static const String version = 'maglis_v4';

  static final Random _rng = Random.secure();
  static final AesGcm _aes = AesGcm.with256bits();

  // Internal 256-bit application pepper to prevent public relay rainbow-table attacks on 5-digit room codes
  static const List<int> _appPepper = [
    0x51,
    0x75,
    0x72,
    0x61,
    0x6e,
    0x4d,
    0x61,
    0x67,
    0x6c,
    0x69,
    0x73,
    0x53,
    0x65,
    0x63,
    0x75,
    0x72,
    0x65,
    0x50,
    0x65,
    0x70,
    0x70,
    0x65,
    0x72,
    0x32,
    0x30,
    0x32,
    0x36,
    0x5f,
    0x76,
    0x32,
    0x21,
    0x24,
  ];

  static int get currentEpoch =>
      MaglisClock.seconds ~/ (15 * 60); // 15-minute rotation window

  static String randomHex32() {
    final bytes = List<int>.generate(32, (_) => _rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Derives blinded tag using HMAC-SHA256 with 256-bit app pepper and dynamic 15-minute epoch.
  static String blindedTag(String code, {int? epoch}) {
    final ep = epoch ?? currentEpoch;
    final hmac = Hmac(sha256, _appPepper);
    final digest = hmac.convert(utf8.encode('${version}_${ep}_$code'));
    return digest.toString().substring(0, 32);
  }

  /// Returns current, previous, and next 15-minute epoch tags.
  static List<String> activeBlindedTags(String code) {
    final ep = currentEpoch;
    return [
      blindedTag(code, epoch: ep),
      blindedTag(code, epoch: ep - 1),
      blindedTag(code, epoch: ep + 1),
    ];
  }

  static final Map<String, SecretKey> _keyCache = {};

  static SecretKey _deriveKey(String code) {
    if (_keyCache.length > 64 && !_keyCache.containsKey(code)) {
      _keyCache.remove(_keyCache.keys.first);
    }
    return _keyCache.putIfAbsent(code, () {
      final hmac = Hmac(sha256, _appPepper);
      final bytes = hmac.convert(utf8.encode('${version}_aes_$code')).bytes;
      return SecretKey(bytes);
    });
  }

  /// Hides a message from whoever does not know the code. There are few codes, so
  /// that keeps out nobody who tries them all: see [MaglisIdentity].
  static Future<String> encrypt(String plain, String code) async {
    final nonce = List<int>.generate(12, (_) => _rng.nextInt(256));
    final box = await _aes.encrypt(
      utf8.encode(plain),
      secretKey: _deriveKey(code),
      nonce: nonce,
    );
    return base64Encode(box.concatenation());
  }

  static Future<String?> decrypt(String b64, String code) async {
    try {
      final raw = base64Decode(b64);
      if (raw.length < 28) return null;
      final box = SecretBox.fromConcatenation(
        raw,
        nonceLength: 12,
        macLength: 16,
      );
      final clear = await _aes.decrypt(box, secretKey: _deriveKey(code));
      return utf8.decode(clear);
    } catch (_) {
      return null;
    }
  }

  /// Returns a signed, ephemeral Nostr event. Signing is slow, so it happens
  /// off the UI thread. A browser has no other thread, so there every message
  /// costs a moment.
  static Future<String> signNostrEvent({
    required String privateKey,
    required String publicKey,
    required List<String> tags,
    required String content,
  }) =>
      compute(_signNostrEvent,
          (privateKey, publicKey, tags, content, MaglisClock.seconds));

  static String _signNostrEvent(
      (String, String, List<String>, String, int) input) {
    final (privateKey, publicKey, tagNames, content, createdAt) = input;
    const kind = 20000;
    final tags = [
      for (final t in tagNames) ['t', t],
    ];
    final id = sha256
        .convert(utf8.encode(
            jsonEncode([0, publicKey, createdAt, kind, tags, content])))
        .toString();
    return jsonEncode([
      'EVENT',
      {
        'id': id,
        'pubkey': publicKey,
        'created_at': createdAt,
        'kind': kind,
        'tags': tags,
        'content': content,
        'sig': bip340.sign(privateKey, id, randomHex32()),
      }
    ]);
  }
}
