import 'dart:async';

import '../config/ice_servers.dart';
import '../config/p2p_config.dart';
import '../errors/p2p_exception.dart';
import '../models/invitation.dart';
import '../room/room.dart';

/// Entry point of the package.
///
/// One instance runs one room at a time because a [SignalingAdapter] serves a
/// single room. Create several instances (each with its own adapter) to
/// participate in several rooms.
final class P2PRooms {
  P2PConfig? _config;
  Room? _room;
  bool _busy = false;

  /// Whether [initialize] was called.
  bool get isInitialized => _config != null;

  /// The active room, if any.
  Room? get currentRoom => _room;

  /// Validates and stores [config].
  ///
  /// When [P2PConfig.iceProviders] are set they are queried here and their
  /// servers are appended to the ICE configuration. Failures are logged and
  /// skipped.
  Future<void> initialize({required P2PConfig config}) async {
    config.validate();
    if (config.iceProviders.isEmpty) {
      _config = config;
      return;
    }
    var ice = config.ice;
    try {
      final fetched = await CompositeIceServerProvider(
        config.iceProviders,
        onError: (Object error) =>
            config.logger?.call('ICE provider failed: $error'),
      ).fetch().timeout(config.iceProviderTimeout);
      ice = ice.withServers(fetched);
    } on TimeoutException {
      config.logger?.call('ICE providers timed out; continuing without them');
    }
    final resolved = config.withIce(ice);
    resolved.validate();
    _config = resolved;
  }

  /// Creates a room and becomes its host.
  ///
  /// Throws [P2PException] with `permissionDenied` when [RoomOptions.audioEnabled]
  /// or [RoomOptions.videoEnabled] is set and access is refused.
  Future<Room> createRoom({RoomOptions options = const RoomOptions()}) {
    return _guard(() => Room.createAsHost(
          config: _requireConfig(),
          options: options,
          onDisposed: _forget,
        ));
  }

  /// Joins a room.
  ///
  /// Provide an [invitation] (or its encoded [invitationCode]) obtained from the
  /// host, or [roomId] together with [token] or [password]. With only a room
  /// identifier the host is discovered through the signaling adapter, which
  /// requires an adapter that can broadcast (WebSocket or LAN).
  ///
  /// When the room requires the host's approval, [onAwaitingApproval] is
  /// called once the host has received the request; the returned future then
  /// completes when the host approves, or fails with `joinDenied`.
  Future<Room> joinRoom({
    String? roomId,
    Invitation? invitation,
    String? invitationCode,
    String? password,
    String? token,
    String? hostId,
    JoinOptions options = const JoinOptions(),
    void Function()? onAwaitingApproval,
  }) {
    return _guard(() {
      final resolved = invitation ??
          (invitationCode == null ? null : Invitation.parse(invitationCode));
      final id = resolved?.roomId ?? roomId;
      if (id == null) {
        throw const P2PException(P2PErrorCode.invalidConfiguration,
            'Provide an invitation or a roomId');
      }
      final secret = password ?? token ?? resolved?.token;
      if (secret == null) {
        throw const P2PException(P2PErrorCode.invalidConfiguration,
            'A password or invitation token is required to join');
      }
      return Room.joinAsGuest(
        config: _requireConfig(),
        roomId: id,
        hostId: resolved?.hostId ?? hostId,
        secret: secret,
        secretIsPassword: password != null,
        hints: resolved?.hints ?? const <String, dynamic>{},
        options: options,
        onDisposed: _forget,
        approvalSeconds: resolved?.approvalSeconds ?? 0,
        onAwaitingApproval: onAwaitingApproval,
      );
    });
  }

  /// Leaves the active room, if any.
  Future<void> dispose() async {
    final room = _room;
    if (room != null) await room.leave();
    _room = null;
    _config = null;
  }

  Future<Room> _guard(Future<Room> Function() action) async {
    if (_room != null || _busy) {
      throw const P2PException(P2PErrorCode.alreadyInRoom,
          'Leave the current room before creating or joining another');
    }
    _busy = true;
    try {
      final room = await action();
      _room = room;
      return room;
    } finally {
      _busy = false;
    }
  }

  void _forget(Room room) {
    if (identical(_room, room)) _room = null;
  }

  P2PConfig _requireConfig() {
    final config = _config;
    if (config == null) {
      throw const P2PException(
          P2PErrorCode.notInitialized, 'Call initialize() first');
    }
    return config;
  }
}
