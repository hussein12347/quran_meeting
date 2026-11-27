import 'dart:async';

import '../errors/p2p_exception.dart';
import '../util/retry_policy.dart';
import 'relay_protocol.dart';
import 'signaling_adapter.dart';

/// Signaling through a self-hosted WebSocket relay.
///
/// Run `server/bin/p2p_rooms_signaling.dart` from this package on any machine
/// you control (a VPS, a Raspberry Pi, a home server). The relay only forwards
/// opaque, authenticated envelopes and never sees media or application data.
/// Use `wss://` behind a TLS terminator to keep SDP metadata private.
final class WebSocketSignalingAdapter implements SignalingAdapter {
  /// Creates an adapter for [serverUri] (`ws://` or `wss://`).
  WebSocketSignalingAdapter(
    this.serverUri, {
    this.headers,
    this.retry = const RetryPolicy(),
    this.connectTimeout = const Duration(seconds: 10),
  });

  /// Relay address.
  final Uri serverUri;

  /// Extra HTTP headers for the upgrade request (for example authorization
  /// understood by a reverse proxy in front of the relay).
  final Map<String, dynamic>? headers;

  /// Reconnection policy for dropped sockets.
  final RetryPolicy retry;

  /// Timeout for connecting and joining.
  final Duration connectTimeout;

  RelayClient? _client;
  final StreamController<SignalingMessage> _messages =
      StreamController<SignalingMessage>.broadcast();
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
    if (serverUri.scheme != 'ws' && serverUri.scheme != 'wss') {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'WebSocket signaling requires a ws:// or wss:// URI');
    }
    await disconnect();
    final client = RelayClient(retry: retry);
    await client.connect(
      serverUri,
      roomId: session.roomId,
      selfId: session.selfId,
      headers: headers,
      timeout: connectTimeout,
    );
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
