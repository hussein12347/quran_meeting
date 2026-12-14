import '../errors/p2p_exception.dart';
import '../signaling/signaling_adapter.dart';
import '../util/retry_policy.dart';
import '../services/share_models.dart';
import 'data_config.dart';
import 'ice_config.dart';
import 'ice_servers.dart';
import 'media_config.dart';

/// Sink for diagnostic messages. Never receives secrets or payloads.
typedef P2PLogger = void Function(String message);

/// Global configuration of a [P2PRooms] instance.
final class P2PConfig {
  /// Creates a configuration.
  const P2PConfig({
    required this.signaling,
    this.ice = const IceConfig(),
    this.media = const MediaConfig(),
    this.data = const DataConfig(),
    this.retry = const RetryPolicy(),
    this.joinTimeout = const Duration(seconds: 45),
    this.connectTimeout = const Duration(seconds: 20),
    this.heartbeatInterval = const Duration(seconds: 5),
    this.heartbeatTimeout = const Duration(seconds: 16),
    this.signalMaxAge = const Duration(minutes: 10),
    this.eventBufferSize = 1024,
    this.iceProviders = const <IceServerProvider>[],
    this.iceProviderTimeout = const Duration(seconds: 8),
    this.hostMigration = true,
    this.logger,
  });

  /// Transport for connection setup messages.
  final SignalingAdapter signaling;

  /// STUN / TURN configuration.
  final IceConfig ice;

  /// Audio and video preferences.
  final MediaConfig media;

  /// Data transport limits.
  final DataConfig data;

  /// Reconnection policy.
  final RetryPolicy retry;

  /// How long `joinRoom` waits for the host. Manual signaling needs minutes.
  final Duration joinTimeout;

  /// How long one recovery attempt waits for the connection to return.
  final Duration connectTimeout;

  /// Interval between liveness pings.
  final Duration heartbeatInterval;

  /// Silence after which a peer connection is considered dead.
  final Duration heartbeatTimeout;

  /// Maximum accepted age of signaling envelopes.
  final Duration signalMaxAge;

  /// Events buffered per paused listener.
  final int eventBufferSize;

  /// Sources of ICE servers fetched at `initialize()` and appended to [ice]
  /// (for example short-lived TURN credentials). A provider that fails or is
  /// too slow is skipped and reported through [logger]; direct connections
  /// keep working without it.
  final List<IceServerProvider> iceProviders;

  /// Overall wait for [iceProviders].
  final Duration iceProviderTimeout;

  /// Whether a guest takes over the host role when the host's connection
  /// is lost for good.
  ///
  /// Turn it off when the host is a fixed person (a teacher) and guests
  /// should rather rejoin: a guest that promoted itself would answer host
  /// discovery and split the room in islands. With migration off the lost
  /// host is still removed (`ParticipantLeft` with reason `connectionLost`),
  /// but nobody claims its role. An explicit hand-over by a host that
  /// leaves (`Room.leave`) is unaffected.
  final bool hostMigration;

  /// Optional diagnostics sink.
  final P2PLogger? logger;

  /// Copy with a different ICE configuration.
  P2PConfig withIce(IceConfig newIce) => P2PConfig(
        signaling: signaling,
        ice: newIce,
        media: media,
        data: data,
        retry: retry,
        joinTimeout: joinTimeout,
        connectTimeout: connectTimeout,
        heartbeatInterval: heartbeatInterval,
        heartbeatTimeout: heartbeatTimeout,
        signalMaxAge: signalMaxAge,
        eventBufferSize: eventBufferSize,
        iceProviders: const <IceServerProvider>[],
        iceProviderTimeout: iceProviderTimeout,
        hostMigration: hostMigration,
        logger: logger,
      );

  /// Copy with a different signaling adapter.
  P2PConfig withSignaling(SignalingAdapter adapter) => P2PConfig(
        signaling: adapter,
        ice: ice,
        media: media,
        data: data,
        retry: retry,
        joinTimeout: joinTimeout,
        connectTimeout: connectTimeout,
        heartbeatInterval: heartbeatInterval,
        heartbeatTimeout: heartbeatTimeout,
        signalMaxAge: signalMaxAge,
        eventBufferSize: eventBufferSize,
        iceProviders: iceProviders,
        iceProviderTimeout: iceProviderTimeout,
        hostMigration: hostMigration,
        logger: logger,
      );

  /// Throws [P2PException] when a value is out of range.
  void validate() {
    ice.validate();
    data.validate();
    media.video.validate();
    retry.validate();
    if (joinTimeout < const Duration(seconds: 5)) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'joinTimeout must be >= 5 s');
    }
    if (connectTimeout < const Duration(seconds: 3)) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'connectTimeout must be >= 3 s');
    }
    if (heartbeatInterval < const Duration(seconds: 1) ||
        heartbeatTimeout < heartbeatInterval * 2) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'heartbeatTimeout must be at least twice heartbeatInterval');
    }
    if (signalMaxAge < const Duration(seconds: 10)) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'signalMaxAge must be >= 10 s');
    }
    if (eventBufferSize < 16) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'eventBufferSize must be >= 16');
    }
  }
}

/// Information a host policy sees when someone asks to join.
final class JoinRequest {
  /// Creates a request description.
  const JoinRequest({
    required this.participantId,
    required this.displayName,
    required this.metadata,
    required this.currentParticipants,
  });

  /// Identifier the joiner will use.
  final String participantId;

  /// Name supplied by the joiner.
  final String? displayName;

  /// Metadata supplied by the joiner.
  final Map<String, dynamic> metadata;

  /// Number of participants already in the room.
  final int currentParticipants;
}

/// Host-side admission decision.
typedef JoinPolicy = Future<bool> Function(JoinRequest request);

/// Options for creating a room.
final class RoomOptions {
  /// Creates options.
  const RoomOptions({
    this.maxParticipants = 5,
    this.audioEnabled = false,
    this.videoEnabled = false,
    this.displayName,
    this.metadata = const <String, dynamic>{},
    this.password,
    this.roomId,
    this.joinPolicy,
    this.requireApproval = false,
    this.approvalTimeout = const Duration(seconds: 60),
    this.screenShare = const ScreenShareSettings(),
  });

  /// Maximum participants including the host (2..32). Mesh cost grows
  /// quadratically; keep video rooms small.
  final int maxParticipants;

  /// Start the microphone when the room opens.
  final bool audioEnabled;

  /// Start the camera when the room opens.
  final bool videoEnabled;

  /// Name shown to other participants.
  final String? displayName;

  /// Opaque metadata shown to other participants.
  final Map<String, dynamic> metadata;

  /// Room password. When null a random invitation token protects the room.
  final String? password;

  /// Custom room identifier; random when null.
  final String? roomId;

  /// Optional admission callback.
  final JoinPolicy? joinPolicy;

  /// Ask the host before letting anybody in: the host application receives a
  /// `JoinRequested` event and calls `approve()` or `deny()`. Combine with
  /// [joinPolicy] to filter automatically first.
  final bool requireApproval;

  /// How long a request waits for the host's answer before it is denied.
  final Duration approvalTimeout;

  /// Screen sharing and remote control rules of the room.
  final ScreenShareSettings screenShare;

  /// Throws [P2PException] when a value is out of range.
  void validate() {
    if (maxParticipants < 2 || maxParticipants > 32) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'maxParticipants must be 2..32');
    }
    if (password != null && password!.length < 6) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'password must have at least 6 characters');
    }
    if (displayName != null && displayName!.length > 64) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'displayName is limited to 64');
    }
    if (approvalTimeout < const Duration(seconds: 5) ||
        approvalTimeout > const Duration(minutes: 10)) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'approvalTimeout must be between 5 seconds and 10 minutes');
    }
    screenShare.validate();
  }
}

/// Options for joining a room.
final class JoinOptions {
  /// Creates options.
  const JoinOptions({
    this.displayName,
    this.metadata = const <String, dynamic>{},
    this.audioEnabled = false,
    this.videoEnabled = false,
  });

  /// Name shown to other participants.
  final String? displayName;

  /// Opaque metadata shown to other participants.
  final Map<String, dynamic> metadata;

  /// Start the microphone after joining.
  final bool audioEnabled;

  /// Start the camera after joining.
  final bool videoEnabled;
}
