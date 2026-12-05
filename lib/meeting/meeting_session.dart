import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:quran_meeting/features/meeting/data/models/mushaf_stroke.dart';
import 'package:quran_meeting/meeting/models/meeting_chat_message.dart';

/// High-level lifecycle of a meeting screen.
enum MeetingPhase { connecting, waitingForHost, connected, failed, ended }

/// Side panels available on tablet and desktop layouts.
enum MeetingSidePanel { none, chat, participants }

enum MeetingFocusKind { share, camera }

/// Which participant, or which screen share, the large stage shows.
@immutable
class MeetingFocus {
  const MeetingFocus.share(this.participantId) : kind = MeetingFocusKind.share;

  const MeetingFocus.camera(this.participantId)
    : kind = MeetingFocusKind.camera;

  final MeetingFocusKind kind;
  final String participantId;
}

/// Immutable snapshot of a connected room, read by the meeting widgets.
@immutable
class MeetingSession {
  const MeetingSession({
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
    this.isInteractiveMushafOpen = false,
    this.mushafPage = 1,
    this.isMushafTwoPage = false,
    this.allStudentsSupportTwoPage = true,
    this.mushafStrokes = const [],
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

  /// What the focused view shows; null means the automatic layout.
  final MeetingFocus? focus;

  final int unreadChatCount;

  /// Media devices known at the last refresh (see MeetingController).
  final List<MediaDeviceInfo> devices;
  final String? selectedMicId;
  final String? selectedSpeakerId;
  final String? selectedCameraId;
  final bool isInteractiveMushafOpen;
  final int mushafPage;
  final bool isMushafTwoPage;
  final bool allStudentsSupportTwoPage;
  final List<MushafStroke> mushafStrokes;
}
