import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Ephemeral event kind (NIP-01, 20000-29999): relays forward these to
/// current subscribers and do not store them.
const int nostrEphemeralKind = 20000;

/// A Nostr event as defined by NIP-01.
final class NostrEvent {
  /// Creates an event from its parts.
  const NostrEvent({
    required this.id,
    required this.pubkey,
    required this.createdAt,
    required this.kind,
    required this.tags,
    required this.content,
    required this.sig,
  });

  /// SHA-256 of the canonical serialization, lowercase hex.
  final String id;

  /// 32-byte public key, lowercase hex.
  final String pubkey;

  /// Unix time in seconds.
  final int createdAt;

  /// Event kind.
  final int kind;

  /// Tags, each a list of strings.
  final List<List<String>> tags;

  /// Payload.
  final String content;

  /// BIP-340 Schnorr signature over [id], lowercase hex.
  final String sig;

  /// JSON object form.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'pubkey': pubkey,
        'created_at': createdAt,
        'kind': kind,
        'tags': tags,
        'content': content,
        'sig': sig,
      };

  /// Parses a relay-supplied map; returns null when any field is missing or
  /// has the wrong type.
  static NostrEvent? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final pubkey = json['pubkey'];
    final createdAt = json['created_at'];
    final kind = json['kind'];
    final tags = json['tags'];
    final content = json['content'];
    final sig = json['sig'];
    if (id is! String ||
        pubkey is! String ||
        createdAt is! int ||
        kind is! int ||
        tags is! List ||
        content is! String ||
        sig is! String) {
      return null;
    }
    final parsedTags = <List<String>>[];
    for (final tag in tags) {
      if (tag is! List || tag.any((Object? e) => e is! String)) return null;
      parsedTags.add(List<String>.from(tag));
    }
    return NostrEvent(
      id: id,
      pubkey: pubkey,
      createdAt: createdAt,
      kind: kind,
      tags: parsedTags,
      content: content,
      sig: sig,
    );
  }

  /// Whether [id] really is the hash of the other fields.
  bool get hasValidId =>
      id == computeNostrEventId(
          pubkey: pubkey,
          createdAt: createdAt,
          kind: kind,
          tags: tags,
          content: content);

  /// Values of the `t` tags.
  List<String> get topicTags => <String>[
        for (final tag in tags)
          if (tag.length >= 2 && tag[0] == 't') tag[1]
      ];
}

/// The event id: SHA-256 of `[0, pubkey, created_at, kind, tags, content]`
/// serialized as compact JSON.
String computeNostrEventId({
  required String pubkey,
  required int createdAt,
  required int kind,
  required List<List<String>> tags,
  required String content,
}) {
  final serialized = jsonEncode(<Object>[0, pubkey, createdAt, kind, tags, content]);
  return sha256.convert(utf8.encode(serialized)).toString();
}

/// Builds the relay message `["REQ", subscriptionId, filter]`.
String nostrReq(String subscriptionId, Map<String, dynamic> filter) =>
    jsonEncode(<Object>['REQ', subscriptionId, filter]);

/// Builds the relay message `["CLOSE", subscriptionId]`.
String nostrClose(String subscriptionId) =>
    jsonEncode(<Object>['CLOSE', subscriptionId]);

/// Builds the relay message `["EVENT", event]`.
String nostrEventMessage(NostrEvent event) =>
    jsonEncode(<Object>['EVENT', event.toJson()]);
