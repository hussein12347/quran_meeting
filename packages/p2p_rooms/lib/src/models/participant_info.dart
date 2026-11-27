import 'enums.dart';

/// Immutable snapshot of one participant.
final class ParticipantInfo {
  /// Creates a snapshot.
  const ParticipantInfo({
    required this.id,
    required this.isHost,
    required this.isSelf,
    required this.joinOrder,
    required this.joinedAt,
    required this.connectionState,
    this.displayName,
    this.metadata = const <String, dynamic>{},
    this.audioEnabled = false,
    this.audioMuted = false,
    this.videoEnabled = false,
  });

  /// Unique participant identifier.
  final String id;

  /// Optional name chosen by the application.
  final String? displayName;

  /// Opaque application metadata (JSON-compatible).
  final Map<String, dynamic> metadata;

  /// Whether this participant currently administers the room.
  final bool isHost;

  /// Whether this is the local participant.
  final bool isSelf;

  /// Position in the order of admission (host creation is 0).
  final int joinOrder;

  /// Time the host admitted the participant.
  final DateTime joinedAt;

  /// Direct connection state (always connected for self).
  final ParticipantConnectionState connectionState;

  /// Whether the participant publishes an audio track.
  final bool audioEnabled;

  /// Whether the published audio track is muted.
  final bool audioMuted;

  /// Whether the participant publishes a video track.
  final bool videoEnabled;

  /// Returns a modified copy.
  ParticipantInfo copyWith({
    bool? isHost,
    ParticipantConnectionState? connectionState,
    bool? audioEnabled,
    bool? audioMuted,
    bool? videoEnabled,
  }) =>
      ParticipantInfo(
        id: id,
        displayName: displayName,
        metadata: metadata,
        isHost: isHost ?? this.isHost,
        isSelf: isSelf,
        joinOrder: joinOrder,
        joinedAt: joinedAt,
        connectionState: connectionState ?? this.connectionState,
        audioEnabled: audioEnabled ?? this.audioEnabled,
        audioMuted: audioMuted ?? this.audioMuted,
        videoEnabled: videoEnabled ?? this.videoEnabled,
      );

  @override
  String toString() => 'ParticipantInfo($id, ${connectionState.name})';
}
