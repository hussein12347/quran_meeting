import 'dart:async';
import 'dart:convert';

import 'package:p2p_rooms/p2p_rooms.dart';

/// In-process signaling for protocol tests: delivers JSON-copied envelopes
/// between adapters that joined the same room.
final class MemorySignalingHub {
  final Map<String, Map<String, MemorySignalingAdapter>> _rooms =
      <String, Map<String, MemorySignalingAdapter>>{};

  /// Every envelope that crossed the hub, in order.
  final List<({String room, String from, String to, Map<String, dynamic> signal})>
      log = <({String room, String from, String to, Map<String, dynamic> signal})>[];

  /// Participants whose signaling connection is currently down.
  final Set<String> offline = <String>{};

  /// Creates an adapter attached to this hub.
  MemorySignalingAdapter adapter() => MemorySignalingAdapter._(this);

  /// Number of participants currently connected, over all rooms.
  int get connectedCount =>
      _rooms.values.fold(0, (int sum, Map<String, MemorySignalingAdapter> m) => sum + m.length);

  /// Injects [signal] as if [from] had sent it to [to].
  void inject(String room, String from, String to, Map<String, dynamic> signal) {
    final target = _rooms[room]?[to];
    if (target == null) return;
    final copy = jsonDecode(jsonEncode(signal)) as Map<String, dynamic>;
    target._deliver(from, copy);
  }
}

/// Adapter backed by a [MemorySignalingHub].
final class MemorySignalingAdapter implements SignalingAdapter {
  MemorySignalingAdapter._(this._hub);

  final MemorySignalingHub _hub;
  final StreamController<SignalingMessage> _controller =
      StreamController<SignalingMessage>.broadcast();
  SignalingSession? _session;

  @override
  SignalingCapabilities get capabilities => const SignalingCapabilities(
      canReachAnyPeer: true, supportsBroadcast: true, supportsTrickleIce: true);

  @override
  Map<String, dynamic> get invitationHints => const <String, dynamic>{};

  @override
  Stream<SignalingMessage> get messages => _controller.stream;

  @override
  Future<void> connect(SignalingSession session) async {
    _session = session;
    _hub._rooms.putIfAbsent(session.roomId, () => <String, MemorySignalingAdapter>{})[
        session.selfId] = this;
  }

  @override
  Future<void> sendSignal(String targetId, Map<String, dynamic> signal) async {
    final session = _session;
    if (session == null) {
      throw const P2PException(
          P2PErrorCode.signalingFailure, 'Adapter is not connected');
    }
    if (_hub.offline.contains(session.selfId)) {
      throw const P2PException(
          P2PErrorCode.signalingFailure, 'Signaling connection is down');
    }
    final peers = _hub._rooms[session.roomId];
    if (peers == null) return;
    final copy = jsonDecode(jsonEncode(signal)) as Map<String, dynamic>;
    for (final entry in peers.entries) {
      if (entry.key == session.selfId) continue;
      if (targetId != SignalingAdapter.broadcastTarget && targetId != entry.key) {
        continue;
      }
      _hub.log.add((
        room: session.roomId,
        from: session.selfId,
        to: entry.key,
        signal: copy,
      ));
      entry.value._deliver(session.selfId, copy);
    }
  }

  void _deliver(String from, Map<String, dynamic> signal) {
    final self = _session?.selfId;
    if (self != null && _hub.offline.contains(self)) return;
    Future<void>.delayed(Duration.zero, () {
      if (!_controller.isClosed) {
        _controller.add(SignalingMessage(senderId: from, signal: signal));
      }
    });
  }

  @override
  Future<void> disconnect() async {
    final session = _session;
    if (session != null) {
      final peers = _hub._rooms[session.roomId];
      peers?.remove(session.selfId);
      if (peers != null && peers.isEmpty) _hub._rooms.remove(session.roomId);
    }
    _session = null;
  }
}
