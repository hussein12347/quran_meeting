import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../rtc/meeting_peer_link.dart';

/// Immutable snapshot of a participant in [MeetingRoom].
final class MeetingParticipant {
  /// Creates a [MeetingParticipant].
  const MeetingParticipant({
    required this.id,
    this.displayName,
    required this.isSelf,
    required this.linkStatus,
    this.audioMuted = false,
    this.videoMuted = false,
    this.remoteStream,
  });

  final String id;
  final String? displayName;
  final bool isSelf;
  final PeerLinkStatus linkStatus;
  final bool audioMuted;
  final bool videoMuted;
  final MediaStream? remoteStream;

  MeetingParticipant copyWith({
    String? displayName,
    PeerLinkStatus? linkStatus,
    bool? audioMuted,
    bool? videoMuted,
    MediaStream? remoteStream,
    bool clearRemoteStream = false,
  }) =>
      MeetingParticipant(
        id: id,
        displayName: displayName ?? this.displayName,
        isSelf: isSelf,
        linkStatus: linkStatus ?? this.linkStatus,
        audioMuted: audioMuted ?? this.audioMuted,
        videoMuted: videoMuted ?? this.videoMuted,
        remoteStream:
            clearRemoteStream ? null : (remoteStream ?? this.remoteStream),
      );
}

