import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../room/participant.dart';

/// Active media topology mode.
enum MeetingTopologyMode {
  /// Direct peer-to-peer mesh (up to 4 participants).
  mesh,

  /// Selective Forwarding Unit (for >4 participants; Phase 6).
  sfu,
}

/// Abstract transport seam allowing mesh today and SFU later behind the same
/// [MeetingRoom] API.
abstract interface class MeetingTransport {
  /// Active topology mode.
  MeetingTopologyMode get mode;

  /// Hard participant cap enforced by the room for this transport.
  int get maxParticipants;
}

/// Default full-mesh transport capped at 4 participants for mobile uplink safety.
final class MeshMeetingTransport implements MeetingTransport {
  /// Creates a [MeshMeetingTransport].
  const MeshMeetingTransport({this.maxParticipants = 4});

  @override
  MeetingTopologyMode get mode => MeetingTopologyMode.mesh;

  @override
  final int maxParticipants;
}

/// Active SFU room session abstraction (e.g. backed by `livekit_client`).
abstract interface class SfuSession {
  /// Stream of remote participant snapshots emitted by the SFU.
  Stream<List<MeetingParticipant>> get remoteParticipants;

  /// Stream of SFU connection errors.
  Stream<String> get errors;

  /// Connects to the SFU room using [roomCode], [localParticipantId], and [token].
  Future<void> connect({
    required String roomCode,
    required String localParticipantId,
    required String token,
    String? displayName,
  });

  /// Publishes or replaces a local [track] (`audio`, `video`, or `screen`).
  Future<void> publishTrack(MediaStreamTrack track, {required String kind});

  /// Unpublishes a local track kind (`audio`, `video`, or `screen`).
  Future<void> unpublishTrack({required String kind});

  /// Updates mute state on the SFU.
  Future<void> setMuted({required String kind, required bool muted});

  /// Disconnects and disposes the SFU session.
  Future<void> disconnect();
}

/// Factory creating an [SfuSession] for a [SfuMeetingTransport].
typedef SfuSessionFactory = SfuSession Function();

/// SFU transport for meetings exceeding the 4-participant mesh cap.
///
/// Publisher uploads a single stream to the SFU; viewers receive from the SFU.
final class SfuMeetingTransport implements MeetingTransport {
  /// Creates an [SfuMeetingTransport].
  const SfuMeetingTransport({
    required this.sfuUrl,
    required this.createSession,
    this.maxParticipants = 24,
  });

  /// SFU endpoint URL (e.g. `wss://livekit.example.com`).
  final Uri sfuUrl;

  /// Factory returning the [SfuSession] implementation.
  final SfuSessionFactory createSession;

  @override
  MeetingTopologyMode get mode => MeetingTopologyMode.sfu;

  @override
  final int maxParticipants;
}

