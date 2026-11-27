import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStream;

import '../errors/p2p_exception.dart';
import '../models/data_types.dart';
import '../models/enums.dart';
import '../models/participant_info.dart';
import '../models/room_info.dart';
import '../services/share_models.dart';
import '../transfer/file_transfer.dart' show FileOffer;

/// Base class of everything a room publishes.
sealed class RoomEvent {
  /// Creates an event.
  RoomEvent({required this.roomId, DateTime? at}) : at = at ?? DateTime.now();

  /// Room the event belongs to.
  final String roomId;

  /// Time the event was produced locally.
  final DateTime at;
}

/// The local participant created the room.
final class RoomCreated extends RoomEvent {
  /// Creates the event.
  RoomCreated({required super.roomId, required this.room});

  /// Room snapshot.
  final RoomInfo room;
}

/// The local participant joined an existing room.
final class RoomJoined extends RoomEvent {
  /// Creates the event.
  RoomJoined({required super.roomId, required this.room});

  /// Room snapshot.
  final RoomInfo room;
}

/// The local participant left the room.
final class RoomLeft extends RoomEvent {
  /// Creates the event.
  RoomLeft({required super.roomId});
}

/// The room ended for everybody.
final class RoomClosed extends RoomEvent {
  /// Creates the event.
  RoomClosed({required super.roomId, required this.closedByHost});

  /// True when the host closed the room, false when it was lost.
  final bool closedByHost;
}

/// A participant entered the room.
final class ParticipantJoined extends RoomEvent {
  /// Creates the event.
  ParticipantJoined({required super.roomId, required this.participant});

  /// New participant.
  final ParticipantInfo participant;
}

/// A participant is gone.
final class ParticipantLeft extends RoomEvent {
  /// Creates the event.
  ParticipantLeft({
    required super.roomId,
    required this.participant,
    required this.reason,
  });

  /// Last known snapshot.
  final ParticipantInfo participant;

  /// Cause of the departure.
  final ParticipantLeaveReason reason;
}

/// The direct connection to a participant changed state.
final class ParticipantConnectionChanged extends RoomEvent {
  /// Creates the event.
  ParticipantConnectionChanged({
    required super.roomId,
    required this.participantId,
    required this.state,
  });

  /// Remote participant.
  final String participantId;

  /// New state.
  final ParticipantConnectionState state;
}

/// A participant changed audio publication or mute state.
final class AudioStateChanged extends RoomEvent {
  /// Creates the event.
  AudioStateChanged({
    required super.roomId,
    required this.participantId,
    required this.enabled,
    required this.muted,
  });

  /// Participant concerned (may be the local one).
  final String participantId;

  /// Whether an audio track is published.
  final bool enabled;

  /// Whether the track is muted.
  final bool muted;
}

/// A participant started or stopped publishing video.
final class VideoStateChanged extends RoomEvent {
  /// Creates the event.
  VideoStateChanged({
    required super.roomId,
    required this.participantId,
    required this.enabled,
  });

  /// Participant concerned (may be the local one).
  final String participantId;

  /// Whether a video track is published.
  final bool enabled;
}

/// A remote media stream became available or changed.
final class RemoteStreamChanged extends RoomEvent {
  /// Creates the event.
  RemoteStreamChanged({
    required super.roomId,
    required this.participantId,
    required this.stream,
  });

  /// Sender of the stream.
  final String participantId;

  /// Stream to attach to a renderer, or null when the participant no longer
  /// has a camera/microphone stream (for example the stream that was shown
  /// turned out to be a screen share and moved to [ScreenShareStream]).
  /// Clear the renderer of this participant when it is null.
  final MediaStream? stream;
}

/// Application data arrived.
final class DataReceived extends RoomEvent {
  /// Creates the event.
  DataReceived({required super.roomId, required this.message});

  /// Message with metadata.
  final DataMessage message;

  /// Participant that sent the data.
  String get senderId => message.senderId;

  /// Decoded payload.
  Object? get data => message.data;
}

/// Aggregate connection health changed.
final class ConnectionStateChanged extends RoomEvent {
  /// Creates the event.
  ConnectionStateChanged({required super.roomId, required this.state});

  /// New aggregate state.
  final RoomConnectionState state;
}

/// Something failed; the room may still be usable.
final class ConnectionError extends RoomEvent {
  /// Creates the event.
  ConnectionError({required super.roomId, required this.error, this.participantId});

  /// Failure description.
  final P2PException error;

  /// Participant concerned, if any.
  final String? participantId;
}

/// Recovery of a participant connection started.
final class Reconnecting extends RoomEvent {
  /// Creates the event.
  Reconnecting({
    required super.roomId,
    required this.participantId,
    required this.attempt,
    required this.delay,
  });

  /// Participant concerned.
  final String participantId;

  /// One-based attempt number.
  final int attempt;

  /// Wait before the attempt starts.
  final Duration delay;
}

/// A participant connection was recovered.
final class Reconnected extends RoomEvent {
  /// Creates the event.
  Reconnected({required super.roomId, required this.participantId});

  /// Participant concerned.
  final String participantId;
}

/// The host role moved to another participant.
final class HostChanged extends RoomEvent {
  /// Creates the event.
  HostChanged({required super.roomId, required this.hostId});

  /// New host.
  final String hostId;
}

/// A participant offers a file. Call [FileOffer.accept] or
/// [FileOffer.reject]; unanswered offers are rejected after
/// `DataConfig.fileOfferTimeout`.
final class FileOffered extends RoomEvent {
  /// Creates the event.
  FileOffered({required super.roomId, required this.offer});

  /// The pending offer.
  final FileOffer offer;
}

/// Someone asked to join and the room requires the host's approval.
///
/// Call [approve] or [deny]; an unanswered request is denied after
/// `RoomOptions.approvalTimeout`. Only the host sees this event.
final class JoinRequested extends RoomEvent {
  /// Creates the event.
  JoinRequested({
    required super.roomId,
    required this.participantId,
    required this.displayName,
    required this.metadata,
    required Future<void> Function() approve,
    required Future<void> Function([String reason]) deny,
  })  : _approve = approve,
        _deny = deny;

  /// Identifier the newcomer will use.
  final String participantId;

  /// Name supplied by the newcomer (untrusted).
  final String? displayName;

  /// Metadata supplied by the newcomer (untrusted).
  final Map<String, dynamic> metadata;

  final Future<void> Function() _approve;
  final Future<void> Function([String reason]) _deny;

  /// Lets the newcomer in.
  Future<void> approve() => _approve();

  /// Refuses the newcomer.
  Future<void> deny([String reason = 'denied']) => _deny(reason);
}

/// A request to join was withdrawn (timeout, the guest left or gave up).
final class JoinRequestEnded extends RoomEvent {
  /// Creates the event.
  JoinRequestEnded({required super.roomId, required this.participantId});

  /// Newcomer concerned.
  final String participantId;
}

/// A security code derived from both DTLS fingerprints is available. Two
/// participants who read the same code to each other prove that nobody
/// tampered with the signaling channel.
final class SecurityCodeAvailable extends RoomEvent {
  /// Creates the event.
  SecurityCodeAvailable(
      {required super.roomId, required this.participantId, required this.code});

  /// Participant on the other end of the connection.
  final String participantId;

  /// Short code, identical on both ends (for example `1234-5678-9012`).
  final String code;
}

/// Why a screen share ended.
enum ScreenShareEndReason {
  /// The sharer stopped it.
  stopped,

  /// The host revoked the sharing slot.
  revoked,

  /// The sharer left the room or lost its connection.
  left,
}

/// A participant (host only) asks for a screen sharing slot and the policy is
/// `ScreenSharePolicy.hostApproves`.
final class ScreenShareRequested extends RoomEvent {
  /// Creates the event.
  ScreenShareRequested({
    required super.roomId,
    required this.participantId,
    required this.displayName,
    required Future<void> Function() approve,
    required Future<void> Function([String reason]) deny,
  })  : _approve = approve,
        _deny = deny;

  /// Participant asking.
  final String participantId;

  /// Its display name.
  final String displayName;

  final Future<void> Function() _approve;
  final Future<void> Function([String reason]) _deny;

  /// Gives the participant a sharing slot.
  Future<void> approve() => _approve();

  /// Refuses.
  Future<void> deny([String reason = 'denied']) => _deny(reason);
}

/// A screen share started (local or remote).
final class ScreenShareStarted extends RoomEvent {
  /// Creates the event.
  ScreenShareStarted({required super.roomId, required this.info});

  /// Description of the share.
  final ScreenShareInfo info;
}

/// A screen share ended.
final class ScreenShareStopped extends RoomEvent {
  /// Creates the event.
  ScreenShareStopped(
      {required super.roomId, required this.participantId, required this.reason});

  /// Sharer.
  final String participantId;

  /// Cause.
  final ScreenShareEndReason reason;
}

/// A sharer paused or resumed its share.
final class ScreenSharePauseChanged extends RoomEvent {
  /// Creates the event.
  ScreenSharePauseChanged(
      {required super.roomId, required this.participantId, required this.paused});

  /// Sharer.
  final String participantId;

  /// New state.
  final bool paused;
}

/// The video of a remote screen share is ready to render.
final class ScreenShareStream extends RoomEvent {
  /// Creates the event.
  ScreenShareStream(
      {required super.roomId, required this.participantId, required this.stream});

  /// Sharer.
  final String participantId;

  /// Stream to attach to an `RTCVideoRenderer`.
  final MediaStream stream;
}

/// Someone asks to control the local shared screen. Call [approve] or [deny].
final class ControlRequested extends RoomEvent {
  /// Creates the event.
  ControlRequested({
    required super.roomId,
    required this.controllerId,
    required this.displayName,
    required Future<void> Function() approve,
    required Future<void> Function() deny,
  })  : _approve = approve,
        _deny = deny;

  /// Participant asking for control.
  final String controllerId;

  /// Its display name.
  final String displayName;

  final Future<void> Function() _approve;
  final Future<void> Function() _deny;

  /// Hands control to the participant.
  Future<void> approve() => _approve();

  /// Refuses.
  Future<void> deny() => _deny();
}

/// The local participant gained or lost control of a remote screen.
final class ControlGranted extends RoomEvent {
  /// Creates the event.
  ControlGranted(
      {required super.roomId, required this.sharerId, required this.granted});

  /// Owner of the controlled screen.
  final String sharerId;

  /// True when control was granted, false when it ended.
  final bool granted;
}

/// The set of participants controlling a shared screen changed.
final class ControlChanged extends RoomEvent {
  /// Creates the event.
  ControlChanged(
      {required super.roomId,
      required this.sharerId,
      required this.controllerIds});

  /// Owner of the screen.
  final String sharerId;

  /// Participants that now control it.
  final List<String> controllerIds;
}

/// An approved controller sent input to the local screen.
final class RemoteInputReceived extends RoomEvent {
  /// Creates the event.
  RemoteInputReceived(
      {required super.roomId, required this.controllerId, required this.input});

  /// Sender (verified to hold control).
  final String controllerId;

  /// Validated input.
  final RemoteInput input;
}

/// A drawing or pointer message arrived for a shared screen.
final class AnnotationReceived extends RoomEvent {
  /// Creates the event.
  AnnotationReceived({
    required super.roomId,
    required this.participantId,
    required this.sharerId,
    required this.annotation,
  });

  /// Author (verified to hold drawing permission).
  final String participantId;

  /// Owner of the shared screen.
  final String sharerId;

  /// Content.
  final Annotation annotation;
}

/// The sharer changed who may draw on its screen.
final class AnnotationPermissionChanged extends RoomEvent {
  /// Creates the event.
  AnnotationPermissionChanged({
    required super.roomId,
    required this.sharerId,
    required this.everyone,
    required this.participantIds,
  });

  /// Owner of the screen.
  final String sharerId;

  /// Whether everybody may draw.
  final bool everyone;

  /// Participants who may draw when [everyone] is false.
  final List<String> participantIds;
}

/// An event produced by an application-defined `RoomExtension`.
final class ExtensionEvent extends RoomEvent {
  /// Creates the event.
  ExtensionEvent(
      {required super.roomId, required this.extensionId, required this.payload});

  /// Extension that produced it.
  final String extensionId;

  /// Whatever the extension chose to publish.
  final Object payload;
}
