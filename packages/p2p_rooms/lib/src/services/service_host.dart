import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStream;

import '../events/room_events.dart';
import '../models/participant_info.dart';

/// Topic of screen sharing control messages.
const String screenTopic = 'p2p.scr';

/// Topic of remote-control handshakes and discrete input (reliable).
const String controlTopic = 'p2p.rc';

/// Topic of continuous pointer movement (unreliable).
const String controlMoveTopic = 'p2p.rc.m';

/// Topic of annotation strokes (reliable).
const String annotationTopic = 'p2p.ann';

/// Topic of the laser pointer (unreliable).
const String laserTopic = 'p2p.ann.l';

/// Prefix of extension topics: `p2p.x.<extensionId>.<topic>`.
const String extensionTopicPrefix = 'p2p.x.';

/// What the room services need from the room that owns them.
abstract interface class RoomServiceHost {
  /// Room identifier.
  String get roomId;

  /// Local participant.
  String get selfId;

  /// Current host.
  String get hostId;

  /// Whether the local participant is the host.
  bool get isHost;

  /// Snapshot of the roster.
  List<ParticipantInfo> get participants;

  /// Whether [id] is a participant of the room.
  bool isMember(String id);

  /// Sends [body] on [topic] to everybody, or only to [to].
  ///
  /// Reliable sends are ordered; unreliable sends may be dropped.
  Future<void> sendJson(String topic, Map<String, dynamic> body,
      {String? to, bool reliable = true});

  /// Publishes [event] to the room's listeners.
  void emit(RoomEvent event);

  /// Looks up an incoming media stream of [participantId] by its id.
  MediaStream? findRemoteStream(String participantId, String streamId);

  /// Tells the room that [streamId] is a screen share, not a camera stream.
  void reclaimRemoteStream(String participantId, String streamId);

  /// Writes a diagnostic line.
  void log(String message);
}

/// Display name of [id] for prompts, or the id when unknown.
String displayNameOf(RoomServiceHost host, String id) {
  for (final participant in host.participants) {
    if (participant.id == id) return participant.displayName ?? id;
  }
  return id;
}
