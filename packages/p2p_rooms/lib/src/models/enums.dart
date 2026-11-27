/// Lifecycle of a room as seen by the local participant.
enum RoomState {
  /// Signaling and the first peer connections are being established.
  connecting,

  /// The room is usable.
  open,

  /// The local participant is leaving or closing the room.
  closing,

  /// The room is finished; the instance cannot be reused.
  closed,
}

/// Aggregate transport health of the local participant.
enum RoomConnectionState {
  /// No peer is connected yet.
  connecting,

  /// All known peers are connected (or the room has no other peers).
  connected,

  /// At least one peer connection is being recovered.
  reconnecting,

  /// The room was left, closed or lost.
  disconnected,
}

/// State of the direct connection to one participant.
enum ParticipantConnectionState {
  /// No connection attempt has started.
  idle,

  /// Negotiation or ICE is in progress.
  connecting,

  /// Media and data can flow.
  connected,

  /// The connection dropped and recovery is in progress.
  reconnecting,

  /// The connection closed in an orderly way.
  disconnected,

  /// Recovery was exhausted.
  failed,
}

/// Delivery guarantee of a data message.
enum DataReliability {
  /// Ordered and retransmitted until delivered.
  reliable,

  /// Unordered, never retransmitted; stale updates may be dropped.
  unreliable,
}

/// Payload type of a data message.
enum DataKind {
  /// A JSON value (object, array, number, string, bool, null).
  json,

  /// UTF-8 text.
  text,

  /// Raw bytes.
  binary,
}

/// Why a participant is no longer in the room.
enum ParticipantLeaveReason {
  /// The participant left on purpose.
  left,

  /// The connection could not be recovered.
  connectionLost,

  /// The host closed the room.
  roomClosed,
}
