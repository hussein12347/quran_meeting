import 'dart:async';

import '../errors/p2p_exception.dart';
import 'lan_hints.dart';
import 'relay_protocol.dart';
import 'signaling_adapter.dart';

/// Browser variant of the local-network adapter.
///
/// Browsers cannot listen on UDP, accept TCP connections or send broadcasts,
/// so on the web this adapter can only **join** a room hosted by a native
/// device, using the LAN addresses carried by the invitation (scan or paste
/// it). It cannot host a room and cannot discover rooms by beacon.
///
/// The browser must also allow the plain `ws://` connection: that works from
/// pages served over `http://` or from `localhost`, and is blocked by mixed
/// content rules from `https://` pages.
final class LocalNetworkSignalingAdapter implements SignalingAdapter {
  /// Creates an adapter. The arguments exist for API parity with native
  /// platforms and have no effect in a browser.
  LocalNetworkSignalingAdapter({
    this.discoveryPort = 47474,
    this.discoveryTimeout = const Duration(seconds: 15),
    this.beaconInterval = const Duration(seconds: 2),
  });

  /// Unused in browsers.
  final int discoveryPort;

  /// Unused in browsers.
  final Duration discoveryTimeout;

  /// Unused in browsers.
  final Duration beaconInterval;

  /// Whether this platform can host a room and discover beacons.
  static const bool supportsHosting = false;

  final StreamController<SignalingMessage> _messages =
      StreamController<SignalingMessage>.broadcast();
  RelayClient? _client;
  StreamSubscription<SignalingMessage>? _subscription;

  @override
  SignalingCapabilities get capabilities => const SignalingCapabilities(
        canReachAnyPeer: true,
        supportsBroadcast: true,
        supportsTrickleIce: true,
      );

  @override
  Map<String, dynamic> get invitationHints => const <String, dynamic>{};

  @override
  Stream<SignalingMessage> get messages => _messages.stream;

  @override
  Future<void> connect(SignalingSession session) async {
    await disconnect();
    if (session.isHost) {
      throw const P2PException(P2PErrorCode.unsupported,
          'Browsers cannot host a local-network room; host from a native app or use WebSocketSignalingAdapter');
    }
    final candidates = lanCandidates(session.hints);
    if (candidates.isEmpty) {
      throw const P2PException(P2PErrorCode.unsupported,
          'Browsers cannot discover local rooms by broadcast; join with an invitation that carries the host address');
    }
    final client = await connectToFirstReachable(candidates, session);
    _client = client;
    _subscription = client.messages.listen(
      _messages.add,
      onError: (Object error) {
        if (!_messages.isClosed) _messages.addError(error);
      },
    );
  }

  @override
  Future<void> sendSignal(String targetId, Map<String, dynamic> signal) async {
    final client = _client;
    if (client == null) {
      throw const P2PException(
          P2PErrorCode.signalingFailure, 'Signaling adapter is not connected');
    }
    await client.send(targetId, signal);
  }

  @override
  Future<void> disconnect() async {
    await _subscription?.cancel();
    _subscription = null;
    final client = _client;
    _client = null;
    await client?.dispose();
  }
}
