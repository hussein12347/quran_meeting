/// Context handed to an adapter when a room starts using it.
final class SignalingSession {
  /// Creates a session description.
  const SignalingSession({
    required this.roomId,
    required this.selfId,
    required this.isHost,
    this.hints = const <String, dynamic>{},
  });

  /// Room the adapter serves.
  final String roomId;

  /// Local participant identifier.
  final String selfId;

  /// Whether the local participant created the room.
  final bool isHost;

  /// Hints copied from the invitation (joiners only).
  final Map<String, dynamic> hints;
}

/// A signal delivered by an adapter.
final class SignalingMessage {
  /// Creates a message.
  const SignalingMessage({required this.senderId, required this.signal});

  /// Transport-level sender (not trusted; the envelope MAC is authoritative).
  final String senderId;

  /// Opaque authenticated envelope produced by the room protocol.
  final Map<String, dynamic> signal;
}

/// What an adapter can do; the room protocol adapts to it.
final class SignalingCapabilities {
  /// Creates a capability description.
  const SignalingCapabilities({
    required this.canReachAnyPeer,
    required this.supportsBroadcast,
    required this.supportsTrickleIce,
  });

  /// The adapter can deliver to any participant without prior contact.
  /// When false, signals to participants other than the host travel through
  /// established peer connections instead.
  final bool canReachAnyPeer;

  /// `sendSignal` accepts [SignalingAdapter.broadcastTarget].
  final bool supportsBroadcast;

  /// Candidates may be sent after the description. When false the room waits
  /// for ICE gathering to finish and sends complete descriptions only.
  final bool supportsTrickleIce;
}

/// Optional capability of an adapter whose transport can be re-established
/// on demand, for example after the device switched from Wi-Fi to mobile
/// data and the old sockets silently stopped working.
abstract interface class ReconnectableSignaling {
  /// Drops the current transport connections and opens new ones, keeping the
  /// session, so signals sent meanwhile are queued instead of lost.
  Future<void> reconnect();
}

/// Transport for connection-setup messages.
///
/// Implementations only move opaque JSON maps; authentication, replay
/// protection and routing live in the room protocol.
abstract interface class SignalingAdapter {
  /// Target value that addresses every other participant of the room.
  static const String broadcastTarget = '*';

  /// Capabilities of this adapter.
  SignalingCapabilities get capabilities;

  /// Data to embed into invitations so joiners can reach this adapter.
  Map<String, dynamic> get invitationHints;

  /// Connects for [session]. Completes when signals can be sent.
  Future<void> connect(SignalingSession session);

  /// Sends [signal] to [targetId].
  Future<void> sendSignal(String targetId, Map<String, dynamic> signal);

  /// Signals addressed to the local participant.
  Stream<SignalingMessage> get messages;

  /// Disconnects and releases all resources. The adapter may be reused.
  Future<void> disconnect();
}
