import 'enums.dart';
import 'participant_info.dart';

/// Immutable snapshot of a room.
final class RoomInfo {
  /// Creates a snapshot.
  const RoomInfo({
    required this.id,
    required this.hostId,
    required this.selfId,
    required this.maxParticipants,
    required this.createdAt,
    required this.state,
    required this.connectionState,
    required this.participants,
  });

  /// Room identifier.
  final String id;

  /// Current host participant identifier.
  final String hostId;

  /// Local participant identifier.
  final String selfId;

  /// Maximum number of participants including the host.
  final int maxParticipants;

  /// Creation time as reported by the original host.
  final DateTime createdAt;

  /// Room lifecycle state.
  final RoomState state;

  /// Aggregate connection health.
  final RoomConnectionState connectionState;

  /// All participants, including the local one, ordered by join order.
  final List<ParticipantInfo> participants;

  @override
  String toString() => 'RoomInfo($id, ${participants.length}/$maxParticipants)';
}
