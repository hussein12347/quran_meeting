part of 'meeting_cubit.dart';

@immutable
sealed class MeetingState {}

final class MeetingConnecting extends MeetingState {}

final class MeetingWaitingForHost extends MeetingState {
  MeetingWaitingForHost({this.attempt = 1});

  final int attempt;
}

/// Which participant or share the large focused view shows.
@immutable
final class MeetingFocus {
  const MeetingFocus.share(this.participantId)
      : kind = MeetingFocusKind.share;

  const MeetingFocus.camera(this.participantId)
      : kind = MeetingFocusKind.camera;

  final MeetingFocusKind kind;
  final String participantId;
}

enum MeetingFocusKind { share, camera }

final class MeetingConnected extends MeetingState {
  MeetingConnected({
    required this.room,
    required this.participants,
    required this.chatMessages,
    required this.connectionState,
    required this.audioEnabled,
    required this.audioMuted,
    required this.videoEnabled,
    required this.isScreenSharing,
    required this.activeShares,
    required this.unreadChatCount,
    required this.devices,
    this.focus,
    this.selectedMicId,
    this.selectedSpeakerId,
    this.selectedCameraId,
    this.actionError,
  });

  final Room room;
  final List<ParticipantInfo> participants;
  final List<MeetingChatMessage> chatMessages;
  final RoomConnectionState connectionState;
  final bool audioEnabled;
  final bool audioMuted;
  final bool videoEnabled;
  final bool isScreenSharing;

  /// Every running screen share (local and remote), with pause state.
  final List<ScreenShareInfo> activeShares;

  /// What the focused view shows; null shows the automatic layout.
  final MeetingFocus? focus;

  final int unreadChatCount;

  /// Media devices known at the last refresh (see MeetingCubit.refreshDevices).
  final List<MediaDeviceInfo> devices;
  final String? selectedMicId;
  final String? selectedSpeakerId;
  final String? selectedCameraId;
  final String? actionError;
}

final class MeetingError extends MeetingState {
  MeetingError(this.message);

  final String message;
}

final class MeetingEnded extends MeetingState {}
