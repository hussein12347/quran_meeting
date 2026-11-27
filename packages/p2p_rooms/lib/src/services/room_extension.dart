import 'dart:async';

import '../models/data_types.dart';
import '../models/enums.dart';
import '../models/participant_info.dart';

/// A message delivered to a [RoomExtension].
final class ExtensionMessage {
  /// Creates a message.
  const ExtensionMessage({
    required this.senderId,
    required this.topic,
    required this.data,
    required this.kind,
    required this.reliability,
  });

  /// Participant that sent it (authenticated by the connection).
  final String senderId;

  /// Topic below the extension, without the `p2p.x.<id>.` prefix.
  final String topic;

  /// Decoded payload: JSON value, [String] or `Uint8List`.
  final Object? data;

  /// Payload kind.
  final DataKind kind;

  /// Channel the message used.
  final DataReliability reliability;
}

/// What an extension can do with its room.
abstract interface class ExtensionContext {
  /// Room identifier.
  String get roomId;

  /// Local participant.
  String get selfId;

  /// Current host.
  String get hostId;

  /// Whether the local participant is the host.
  bool get isHost;

  /// Snapshot of the participants.
  List<ParticipantInfo> get participants;

  /// Sends [data] on [topic] (below the extension) to everybody or to [to].
  ///
  /// Reliable messages are ordered and chunked like `Room.sendData`.
  Future<SendReport> send(
    String topic,
    Object? data, {
    String? to,
    DataReliability reliability = DataReliability.reliable,
  });

  /// Publishes [payload] to the room's event stream as an `ExtensionEvent`.
  void emit(Object payload);

  /// Writes a diagnostic line through the configured logger.
  void log(String message);
}

/// Base class for application-defined room features.
///
/// An extension is a small object with its own message namespace. Register it
/// with `Room.registerExtension`; every participant that should take part
/// registers an extension with the same [id]. Messages never collide with
/// application topics or with other extensions, and the extension needs no
/// access to the package internals: the built-in screen sharing, remote control
/// and annotation features are built from the same ideas.
///
/// ```dart
/// class PollExtension extends RoomExtension {
///   @override
///   String get id => 'poll';
///   late ExtensionContext _ctx;
///   @override
///   void attach(ExtensionContext context) => _ctx = context;
///   @override
///   void onMessage(ExtensionMessage message) =>
///       _ctx.emit({'vote': message.data, 'from': message.senderId});
///   Future<void> vote(String option) => _ctx.send('vote', option);
/// }
/// ```
abstract class RoomExtension {
  /// Creates an extension.
  RoomExtension();

  /// Unique name: 2 to 32 characters of a-z, 0-9 and `_`, starting with a
  /// letter.
  String get id;

  /// Called once when the extension is registered.
  void attach(ExtensionContext context) {}

  /// A message arrived on one of this extension's topics.
  void onMessage(ExtensionMessage message) {}

  /// A participant became reachable (its control channel opened).
  void onParticipantJoined(ParticipantInfo participant) {}

  /// A participant left or was removed.
  void onParticipantLeft(ParticipantInfo participant) {}

  /// The host role moved.
  void onHostChanged(String hostId) {}

  /// Called when the extension is unregistered or the room closes.
  void detach() {}
}

/// Whether [id] is acceptable as an extension identifier.
bool isValidExtensionId(String id) => RegExp(r'^[a-z][a-z0-9_]{1,31}$').hasMatch(id);
