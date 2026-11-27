import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../errors/p2p_exception.dart';
import '../util/retry_policy.dart';
import 'signaling_adapter.dart';
import 'ws/ws_connect.dart';

/// Largest relayed JSON text accepted by clients and the hub.
const int relayMaxMessageBytes = 128 * 1024;

/// WebSocket client of the relay protocol shared by the WebSocket and LAN
/// adapters (and implemented by `server/bin/p2p_rooms_signaling.dart`).
///
/// Client to relay: `{"op":"join","room":R,"id":ID}` then
/// `{"op":"signal","to":ID|"*","data":{...}}`.
/// Relay to client: `{"op":"joined"}`, `{"op":"error","reason":"..."}` and
/// `{"op":"signal","from":ID,"data":{...}}`. The relay stamps `from` itself.
final class RelayClient {
  /// Creates a client. Reconnects with [retry] when the socket drops.
  RelayClient({this.retry = const RetryPolicy(), this.logger});

  /// Reconnection policy after an established connection drops.
  final RetryPolicy retry;

  /// Diagnostics sink.
  final void Function(String message)? logger;

  final StreamController<SignalingMessage> _messages =
      StreamController<SignalingMessage>.broadcast();
  WebSocketChannel? _socket;
  StreamSubscription<dynamic>? _socketSubscription;
  Uri? _uri;
  String? _roomId;
  String? _selfId;
  Map<String, dynamic>? _headers;
  bool _closing = false;
  bool _reconnecting = false;

  /// Incoming signals.
  Stream<SignalingMessage> get messages => _messages.stream;

  /// Whether a joined socket is currently open.
  bool get isConnected => _socket != null && _socket!.closeCode == null;

  /// Connects and joins the room; throws [P2PException] on failure.
  Future<void> connect(
    Uri uri, {
    required String roomId,
    required String selfId,
    Map<String, dynamic>? headers,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    _uri = uri;
    _roomId = roomId;
    _selfId = selfId;
    _headers = headers;
    _closing = false;
    await _open(timeout);
  }

  Future<void> _open(Duration timeout) async {
    final uri = _uri!;
    final WebSocketChannel socket;
    try {
      socket = openWebSocket(uri, headers: _headers);
    } on P2PException {
      rethrow;
    } catch (error) {
      throw P2PException(
          P2PErrorCode.signalingFailure, 'Cannot reach signaling server $uri',
          cause: error);
    }
    try {
      await socket.ready.timeout(timeout);
    } catch (error) {
      unawaited(_closeQuietly(socket));
      throw P2PException(
          P2PErrorCode.signalingFailure, 'Cannot reach signaling server $uri',
          cause: error);
    }
    final joined = Completer<void>();
    final subscription = socket.stream.listen(
      (Object? data) => _onData(data, joined),
      onDone: () => _onClosed(socket, joined),
      onError: (Object error) => _onClosed(socket, joined),
      cancelOnError: true,
    );
    socket.sink.add(jsonEncode(<String, dynamic>{
      'op': 'join',
      'room': _roomId,
      'id': _selfId,
    }));
    try {
      await joined.future.timeout(timeout);
    } catch (error) {
      await subscription.cancel();
      await _closeQuietly(socket);
      if (error is P2PException) rethrow;
      throw P2PException(P2PErrorCode.signalingFailure,
          'Signaling server did not confirm the join',
          cause: error);
    }
    _socket = socket;
    _socketSubscription = subscription;
  }

  static Future<void> _closeQuietly(WebSocketChannel socket) async {
    try {
      await socket.sink.close();
    } catch (_) {}
  }

  void _onData(Object? data, Completer<void> joined) {
    if (data is! String || data.length > relayMaxMessageBytes) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(data);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    switch (decoded['op']) {
      case 'joined':
        if (!joined.isCompleted) joined.complete();
      case 'error':
        if (!joined.isCompleted) {
          joined.completeError(P2PException(P2PErrorCode.signalingFailure,
              'Signaling server refused: ${decoded['reason']}'));
        }
      case 'signal':
        final from = decoded['from'];
        final body = decoded['data'];
        if (from is String && body is Map && !_messages.isClosed) {
          _messages.add(SignalingMessage(
              senderId: from, signal: Map<String, dynamic>.from(body)));
        }
    }
  }

  void _onClosed(WebSocketChannel socket, Completer<void> joined) {
    if (!joined.isCompleted) {
      joined.completeError(const P2PException(
          P2PErrorCode.signalingFailure, 'Signaling connection closed'));
    }
    final wasActive = _socket == socket;
    if (wasActive) {
      _socket = null;
      _socketSubscription = null;
    }
    if (wasActive && !_closing && !_reconnecting) unawaited(_reconnect());
  }

  Future<void> _reconnect() async {
    _reconnecting = true;
    try {
      for (var attempt = 1; attempt <= retry.maxAttempts && !_closing; attempt++) {
        await Future<void>.delayed(retry.delayFor(attempt, random: Random()));
        if (_closing) return;
        try {
          await _open(const Duration(seconds: 10));
          logger?.call('Signaling reconnected');
          return;
        } catch (error) {
          logger?.call('Signaling reconnect $attempt failed: $error');
        }
      }
      if (!_closing && !_messages.isClosed) {
        _messages.addError(const P2PException(P2PErrorCode.signalingFailure,
            'Signaling connection lost and could not be restored'));
      }
    } finally {
      _reconnecting = false;
    }
  }

  /// Sends [signal] through the relay.
  Future<void> send(String to, Map<String, dynamic> signal) async {
    final socket = _socket;
    if (socket == null || socket.closeCode != null) {
      throw const P2PException(
          P2PErrorCode.signalingFailure, 'Signaling connection is down');
    }
    final text = jsonEncode(
        <String, dynamic>{'op': 'signal', 'to': to, 'data': signal});
    if (text.length > relayMaxMessageBytes) {
      throw const P2PException(
          P2PErrorCode.messageTooLarge, 'Signal exceeds relay limit');
    }
    socket.sink.add(text);
  }

  /// Closes the socket and stops reconnecting.
  Future<void> close() async {
    _closing = true;
    final socket = _socket;
    final subscription = _socketSubscription;
    _socket = null;
    _socketSubscription = null;
    await subscription?.cancel();
    if (socket != null) await _closeQuietly(socket);
  }

  /// Releases the message stream; the client cannot be reused afterwards.
  Future<void> dispose() async {
    await close();
    await _messages.close();
  }
}
