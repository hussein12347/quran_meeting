import '../topology/meeting_transport.dart';
import 'participant.dart';

/// Explicit state machine states for [MeetingRoom] (no overlapping booleans).
enum MeetingRoomState {
  /// Initial state before `join()`.
  idle,

  /// Connecting to signaling & fetching token/ICE config.
  joining,

  /// Connected to signaling, alone in the room waiting for a peer.
  waiting,

  /// At least one peer is establishing WebRTC ICE/DTLS.
  connecting,

  /// Media flowing and signaling healthy.
  connected,

  /// Media flowing while signaling is offline or ICE is relayed.
  degraded,

  /// All peers disconnected; attempting recovery.
  reconnecting,

  /// Cleanly left or closed.
  ended,

  /// Unrecoverable failure (e.g., room full, signaling unreachable).
  failed,
}

/// Sealed events emitted by [MeetingRoom] to the UI.
sealed class MeetingEvent {
  const MeetingEvent();
}

/// Room state transitioned from [previous] to [current] due to [reason].
final class MeetingStateChanged extends MeetingEvent {
  const MeetingStateChanged({
    required this.previous,
    required this.current,
    required this.reason,
  });

  final MeetingRoomState previous;
  final MeetingRoomState current;
  final String reason;
}

/// Roster or participant state changed.
final class MeetingParticipantsChanged extends MeetingEvent {
  const MeetingParticipantsChanged(this.participants);

  final List<MeetingParticipant> participants;
}

/// Active topology changed or reported.
final class MeetingTopologyChanged extends MeetingEvent {
  const MeetingTopologyChanged(this.mode);

  final MeetingTopologyMode mode;
}

/// Non-fatal or fatal room error surfaced to the UI.
final class MeetingErrorEvent extends MeetingEvent {
  const MeetingErrorEvent(this.message);

  final String message;
}

/// Screen-sharing active state changed.
final class MeetingScreenShareChanged extends MeetingEvent {
  const MeetingScreenShareChanged({
    required this.isSharing,
    this.sharerId,
  });

  final bool isSharing;
  final String? sharerId;
}

