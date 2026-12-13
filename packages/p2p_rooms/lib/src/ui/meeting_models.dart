import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../api/p2p_rooms.dart';
import '../config/ice_config.dart';
import '../config/ice_servers.dart';
import '../config/media_config.dart';
import '../config/p2p_config.dart';
import '../room/room.dart';
import '../services/share_models.dart';
import '../signaling/nostr/nostr_signaling_adapter.dart';
import '../util/retry_policy.dart';

/// High-level lifecycle of a meeting screen.
enum MeetingPhase {
  /// Not joined yet ([MeetingRoomController.join] was not called).
  idle,

  /// Connecting for the first time.
  connecting,

  /// A guest waits for the host to open the room; retried automatically.
  waitingForHost,

  /// In the room.
  connected,

  /// Joining failed and will not be retried automatically.
  failed,

  /// The meeting is over for this participant.
  ended,
}

/// What the large stage shows when the user picked something.
enum MeetingFocusKind {
  /// A screen share.
  share,

  /// A participant's camera.
  camera,
}

/// Which participant, or which screen share, the large stage shows.
@immutable
final class MeetingFocus {
  /// Focus on the screen share of [participantId].
  const MeetingFocus.share(this.participantId) : kind = MeetingFocusKind.share;

  /// Focus on the camera of [participantId].
  const MeetingFocus.camera(this.participantId)
      : kind = MeetingFocusKind.camera;

  /// Share or camera.
  final MeetingFocusKind kind;

  /// Participant whose share or camera is shown.
  final String participantId;
}

/// One chat message of the built-in meeting chat.
@immutable
final class MeetingChatEntry {
  /// Creates a message.
  const MeetingChatEntry({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.text,
    required this.timestamp,
    required this.isSelf,
  });

  /// Local identifier.
  final String id;

  /// Participant that wrote it.
  final String senderId;

  /// Display name at the time it arrived.
  final String senderName;

  /// Message text.
  final String text;

  /// Local arrival (or send) time.
  final DateTime timestamp;

  /// Whether the local participant wrote it.
  final bool isSelf;
}

/// Something the user should know about; carries no text, so the
/// application can phrase it in any language (see
/// `MeetingRoomView.onNotice`). [detail] is a technical description for
/// logs, not for display.
enum MeetingNoticeKind {
  /// The camera could not start (permission, busy, missing).
  cameraFailed,

  /// The microphone could not start.
  microphoneFailed,

  /// Screen sharing could not start.
  screenShareFailed,

  /// Selecting an input or output device failed.
  deviceFailed,

  /// Any other action failed.
  actionFailed,
}

/// A notice raised by [MeetingRoomController].
@immutable
final class MeetingNotice {
  /// Creates a notice.
  const MeetingNotice(this.kind, [this.detail]);

  /// What happened.
  final MeetingNoticeKind kind;

  /// Technical description, for logs.
  final String? detail;
}

/// A live connection produced by a [MeetingConnector].
final class MeetingConnection {
  /// Creates a connection.
  const MeetingConnection({required this.p2p, required this.room});

  /// The instance owning [room]; disposed when the meeting leaves it.
  final P2PRooms p2p;

  /// The joined or created room.
  final Room room;
}

/// What [MeetingRoomController] asks a [MeetingConnector] to do.
final class MeetingJoinRequest {
  /// Creates a request.
  const MeetingJoinRequest({
    required this.displayName,
    required this.audioEnabled,
    required this.videoEnabled,
    required this.clientId,
    required this.joinTimeout,
    required this.isRejoin,
    required this.logger,
  });

  /// Name shown to the others.
  final String displayName;

  /// Start with the microphone on.
  final bool audioEnabled;

  /// Start with the camera on.
  final bool videoEnabled;

  /// Stable id of this device for the whole meeting. Put it in the join
  /// metadata as `cid` so the host replaces the stale entry on a rejoin.
  final String clientId;

  /// How long a guest waits for the host.
  final Duration joinTimeout;

  /// Whether this joins again after the connection was lost.
  final bool isRejoin;

  /// Diagnostics sink feeding the connection log.
  final P2PLogger logger;

  /// Join metadata to pass to `RoomOptions` / `JoinOptions`.
  Map<String, dynamic> get metadata => <String, dynamic>{'cid': clientId};
}

/// Creates (host) or joins (guest) the room of a meeting.
typedef MeetingConnector = Future<MeetingConnection> Function(
    MeetingJoinRequest request);

/// Ready-made [MeetingConnector] over public Nostr relays: no server needed.
///
/// Every participant uses the same [roomId] and [password]; the one with
/// [isHost] creates the room. The Nostr key is derived from both, so they
/// are all that has to be shared (for example in an invitation link).
final class NostrMeetingConnector {
  /// Creates a connector.
  NostrMeetingConnector({
    required this.roomId,
    required this.password,
    required this.isHost,
    required this.relays,
    this.ice = const IceConfig(),
    this.iceProviders = const <IceServerProvider>[],
    this.media = const MediaConfig(
      video: VideoConfig(frameRate: 20, maxBitrateKbps: 450),
    ),
    this.maxParticipants = 12,
    this.screenShare = const ScreenShareSettings(
      policy: ScreenSharePolicy.anyone,
      maxConcurrent: 4,
    ),
  });

  /// Room identifier shared by everybody.
  final String roomId;

  /// Room secret shared by everybody.
  final String password;

  /// Whether this participant creates the room.
  final bool isHost;

  /// Nostr relays (`wss://...`).
  final List<Uri> relays;

  /// STUN / TURN servers.
  final IceConfig ice;

  /// Extra ICE server sources (short-lived TURN credentials).
  final List<IceServerProvider> iceProviders;

  /// Capture and encoding preferences.
  final MediaConfig media;

  /// Room capacity (host only).
  final int maxParticipants;

  /// Screen sharing rules (host only).
  final ScreenShareSettings screenShare;

  /// Connects as described by [request].
  Future<MeetingConnection> call(MeetingJoinRequest request) async {
    final p2p = P2PRooms();
    final secret = sha256.convert(utf8.encode('p2p_meeting|$roomId|$password'));
    await p2p.initialize(
      config: P2PConfig(
        signaling: NostrSignalingAdapter(
          relays: relays,
          initialSecret: Uint8List.fromList(secret.bytes),
        ),
        ice: ice,
        iceProviders: iceProviders,
        media: media,
        retry: const RetryPolicy(
          maxAttempts: 12,
          maxDelay: Duration(seconds: 15),
          iceRestartAttempts: 4,
        ),
        joinTimeout: request.joinTimeout,
        hostMigration: false,
        logger: request.logger,
      ),
    );
    try {
      final room = isHost
          ? await p2p.createRoom(
              options: RoomOptions(
                roomId: roomId,
                password: password,
                maxParticipants: maxParticipants,
                audioEnabled: request.audioEnabled,
                videoEnabled: request.videoEnabled,
                displayName: request.displayName,
                metadata: request.metadata,
                requireApproval: false,
                screenShare: screenShare,
              ),
            )
          : await p2p.joinRoom(
              roomId: roomId,
              password: password,
              options: JoinOptions(
                displayName: request.displayName,
                audioEnabled: request.audioEnabled,
                videoEnabled: request.videoEnabled,
                metadata: request.metadata,
              ),
            );
      return MeetingConnection(p2p: p2p, room: room);
    } catch (_) {
      await p2p.dispose();
      rethrow;
    }
  }
}
