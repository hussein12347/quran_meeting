import 'dart:convert';

import 'package:nostr_core_dart/nostr.dart' as nostr;

import '../signaling/nostr/nostr_event.dart';
import 'chat_identity.dart';

/// An unsigned inner event (NIP-59 "rumor").
final class Rumor {
  /// Creates a rumor and computes its id.
  factory Rumor({
    required String pubkey,
    required int createdAt,
    required int kind,
    required List<List<String>> tags,
    required String content,
  }) =>
      Rumor._(
        computeNostrEventId(
            pubkey: pubkey,
            createdAt: createdAt,
            kind: kind,
            tags: tags,
            content: content),
        pubkey,
        createdAt,
        kind,
        tags,
        content,
      );

  const Rumor._(
      this.id, this.pubkey, this.createdAt, this.kind, this.tags, this.content);

  /// Parses and validates the id of a decrypted rumor; null when invalid.
  static Rumor? fromJson(Map<String, dynamic> json) {
    final pubkey = json['pubkey'];
    final createdAt = json['created_at'];
    final kind = json['kind'];
    final content = json['content'];
    final tags = json['tags'];
    final id = json['id'];
    if (pubkey is! String ||
        createdAt is! int ||
        kind is! int ||
        content is! String ||
        tags is! List ||
        id is! String) {
      return null;
    }
    final parsed = <List<String>>[];
    for (final tag in tags) {
      if (tag is! List) return null;
      parsed.add(<String>[for (final e in tag) e.toString()]);
    }
    final rumor = Rumor(
        pubkey: pubkey,
        createdAt: createdAt,
        kind: kind,
        tags: parsed,
        content: content);
    return rumor.id == id ? rumor : null;
  }

  /// SHA-256 id.
  final String id;

  /// Author (verified against the seal by the wrapper).
  final String pubkey;

  /// Unix seconds.
  final int createdAt;

  /// Event kind.
  final int kind;

  /// Tags.
  final List<List<String>> tags;

  /// Payload.
  final String content;

  /// Values of the first tag named [name] (without the name), or null.
  List<String>? tag(String name) {
    for (final t in tags) {
      if (t.isNotEmpty && t[0] == name) return t.sublist(1);
    }
    return null;
  }

  /// All values of the second element of tags named [name].
  List<String> tagValues(String name) => <String>[
        for (final t in tags)
          if (t.length >= 2 && t[0] == name) t[1]
      ];
}

/// Wraps rumors for one recipient and unwraps incoming wraps.
abstract interface class GiftWrapper {
  /// Returns a signed kind-1059 event (as JSON) readable only by [recipient].
  Future<Map<String, dynamic>> wrap(
      Rumor rumor, ChatIdentity me, String recipient);

  /// Returns the rumor of [wrapEvent], or null when it is not for [me],
  /// is malformed, or fails authentication.
  Future<Rumor?> unwrap(Map<String, dynamic> wrapEvent, ChatIdentity me);
}

/// NIP-17 / NIP-59 wrapping through 0xchat's `nostr_core_dart`, so wraps are
/// the same format the 0xchat app produces and reads.
///
/// Written against the `nostr_core_dart` source studied in the 0xchat-app
/// repositories; the resolved package version must expose `Nip17.encode` and
/// `Nip17.decode` with these signatures. Never run against a real relay.
final class Nip17GiftWrapper implements GiftWrapper {
  /// Creates the wrapper.
  const Nip17GiftWrapper();

  @override
  Future<Map<String, dynamic>> wrap(
      Rumor rumor, ChatIdentity me, String recipient) async {
    final inner = await nostr.Event.fromJson(<String, dynamic>{
      'id': rumor.id,
      'pubkey': rumor.pubkey,
      'created_at': rumor.createdAt,
      'kind': rumor.kind,
      'tags': rumor.tags,
      'content': rumor.content,
      'sig': '',
    }, verify: false);
    final wrapped = await nostr.Nip17.encode(
        inner, recipient, me.publicKey, me.privateKey);
    return Map<String, dynamic>.from(
        jsonDecode(jsonEncode(wrapped.toJson())) as Map);
  }

  @override
  Future<Rumor?> unwrap(Map<String, dynamic> wrapEvent, ChatIdentity me) async {
    try {
      if (wrapEvent['kind'] != 1059) return null;
      final event = await nostr.Event.fromJson(wrapEvent, verify: false);
      final inner =
          await nostr.Nip17.decode(event, me.publicKey, me.privateKey);
      if (inner == null) return null;
      return Rumor.fromJson(
          Map<String, dynamic>.from(jsonDecode(jsonEncode(inner.toJson())) as Map));
    } catch (_) {
      return null;
    }
  }
}
