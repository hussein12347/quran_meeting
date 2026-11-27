/// Machine-readable failure categories.
enum P2PErrorCode {
  /// The facade or a room was used before initialization.
  notInitialized,

  /// The facade or room was already disposed.
  disposed,

  /// A room is already active on this instance.
  alreadyInRoom,

  /// A configuration or argument value is invalid.
  invalidConfiguration,

  /// The signaling channel failed or is unavailable.
  signalingFailure,

  /// A signal or invitation failed authentication.
  authenticationFailed,

  /// The room has no free slots.
  roomFull,

  /// The host denied the join request.
  joinDenied,

  /// No host answered before the join timeout.
  joinTimeout,

  /// A peer connection could not be established or was lost.
  connectionFailed,

  /// A data channel is closed or unusable.
  dataChannelClosed,

  /// A payload exceeds the configured size limit.
  messageTooLarge,

  /// A data channel did not drain in time.
  backpressureTimeout,

  /// The user or the OS denied microphone or camera access.
  permissionDenied,

  /// A media device or track failed.
  mediaFailure,

  /// A peer sent data that violates the protocol.
  protocolViolation,

  /// The operation is not supported on this platform or configuration.
  unsupported,

  /// The operation is only allowed for the room host.
  hostOnly,

  /// The receiver declined a file transfer.
  transferRejected,

  /// A file transfer was cancelled by either side.
  transferCancelled,

  /// A file transfer failed (connection lost, stalled, corrupted).
  transferFailed,

  /// The action needs a permission the participant does not hold (for
  /// example controlling a screen that was not handed over).
  notAuthorized,

  /// A limited resource (a sharing slot, a controller seat) is taken.
  resourceBusy,
}

/// Exception thrown by every public operation of this package.
class P2PException implements Exception {
  /// Creates an exception.
  const P2PException(this.code, this.message, {this.cause, this.peerId});

  /// Failure category.
  final P2PErrorCode code;

  /// Human readable description.
  final String message;

  /// Underlying error, if any.
  final Object? cause;

  /// Remote participant concerned, if any.
  final String? peerId;

  @override
  String toString() => 'P2PException(${code.name}): $message'
      '${peerId == null ? '' : ' [peer $peerId]'}'
      '${cause == null ? '' : ' caused by $cause'}';
}
