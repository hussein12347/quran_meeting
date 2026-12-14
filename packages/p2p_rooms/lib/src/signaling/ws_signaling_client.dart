import 'dart:async';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'signaling_client.dart';
import 'signaling_codec.dart';

/// Function that opens a [WebSocketChannel] for [uri]; injectable for tests.
typedef SignalingSocketOpener = WebSocketChannel Function(Uri uri);

/// Exponential backoff with ±20% jitter (1s, 2s, 4s, 8s, 16s, 30s cap).
class SignalingBackoffSchedule {
  /// Creates a backoff calculator.
  SignalingBackoffSchedule({Random? random}) : _random = random ?? Random.secure();

  final Random _random;

  static const List<int> _baseSeconds = <int>[1, 2, 4, 8, 16, 30];

  /// Computes the delay for 1-based [attempt], applying ±20% jitter.
  Duration delayFor(int attempt) {
    final clampedIndex = (attempt - 1).clamp(0, _baseSeconds.length - 1);
    final baseMs = _baseSeconds[clampedIndex] * 1000;
    final jitterFactor = 0.8 + (_random.nextDouble() * 0.4); // [0.8, 1.2]
    return Duration(milliseconds: (baseMs * jitterFactor).round());
  }
}

/// WebSocket implementation of [MeetingSignaling] with:
/// - Multi-endpoint failover (`endpoints` tried in order)
/// - 15s heartbeat; 2 missed pongs treats the socket as dead and reconnects
/// - Exponential backoff with ±20% jitter (1..30s cap)
/// - Seamless `hello { resumeToken }` resume without a full rejoin
final class WsSignalingClient implements MeetingSignaling {
  /// Creates a WebSocket signaling client.
  WsSignalingClient({
    required List<Uri> endpoints,
    this.heartbeatInterval = const Duration(seconds: 15),
    this.maxMissedPongs = 2,
    this.maxReconnectAttempts = 12,
    SignalingSocketOpener? socketOpener,
    SignalingBackoffSchedule? backoff,
  })  : _endpoints = List<Uri>.unmodifiable(endpoints),
        _socketOpener = socketOpener ?? WebSocketChannel.connect,
        _backoff = backoff ?? SignalingBackoffSchedule() {
    if (_endpoints.isEmpty) {
      throw ArgumentError.value(endpoints, 'endpoints', 'Must not be empty');
    }
    for (final uri in _endpoints) {
      if (uri.scheme != 'ws' && uri.scheme != 'wss') {
        throw ArgumentError.value(uri, 'endpoints', 'Must use ws:// or wss://');
      }
    }
  }

  final List<Uri> _endpoints;

  /// Interval between `ping` heartbeats.
  final Duration heartbeatInterval;

  /// Number of missed `pong` responses before treating the socket as dead.
  final int maxMissedPongs;

  /// Maximum consecutive reconnect attempts across failover cycles.
  final int maxReconnectAttempts;

  final SignalingSocketOpener _socketOpener;
  final SignalingBackoffSchedule _backoff;

  final StreamController<SignalingEnvelope> _envelopes =
      StreamController<SignalingEnvelope>.broadcast();
  final StreamController<SignalingConnectionState> _states =
      StreamController<SignalingConnectionState>.broadcast();

  SignalingConnectionState _state = SignalingConnectionState.disconnected;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;

  String _roomCode = '';
  String _participantId = '';
  String? _displayName;
  String? _resumeToken;
  JoinTokenProvider? _joinTokenProvider;
  int _endpointIndex = 0;
  int _outgoingSeq = 0;
  int _missedPongs = 0;
  int _reconnectAttempt = 0;
  bool _intentionallyClosed = true;

  @override
  Stream<SignalingEnvelope> get envelopes => _envelopes.stream;

  @override
  Stream<SignalingConnectionState> get connectionState => _states.stream;

  @override
  SignalingConnectionState get currentState => _state;

  void _setState(SignalingConnectionState next) {
    if (_state == next) return;
    _state = next;
    if (!_states.isClosed) {
      _states.add(next);
    }
  }

  @override
  Future<void> connect({
    required String roomCode,
    required String localParticipantId,
    required JoinTokenProvider joinToken,
    String? displayName,
  }) async {
    await disconnect();
    _intentionallyClosed = false;
    _roomCode = SignalingCodec.normalizeRoomCode(roomCode);
    _participantId = localParticipantId;
    _joinTokenProvider = joinToken;
    _displayName = displayName;
    _resumeToken = null;
    _reconnectAttempt = 0;
    _setState(SignalingConnectionState.connecting);
    await _openCurrentEndpoint(isResume: false);
  }

  Future<void> _openCurrentEndpoint({required bool isResume}) async {
    if (_intentionallyClosed) return;
    _teardownSocketOnly();

    Object? lastError;
    for (var tried = 0; tried < _endpoints.length; tried++) {
      if (_intentionallyClosed) return;
      final idx = (_endpointIndex + tried) % _endpoints.length;
      final uri = _endpoints[idx];
      try {
        final channel = _socketOpener(uri);
        await channel.ready;
        if (_intentionallyClosed) {
          await channel.sink.close();
          return;
        }
        _endpointIndex = idx;
        _channel = channel;
        _missedPongs = 0;
        _reconnectAttempt = 0;
        _sub = channel.stream.listen(
          _onRawFrame,
          onError: (_) => _onSocketDead(),
          onDone: _onSocketDead,
          cancelOnError: true,
        );
        _startHeartbeat();
        _setState(SignalingConnectionState.connected);
        if (isResume && _resumeToken != null) {
          await send(
            HelloEnvelope(
              room: _roomCode,
              from: _participantId,
              seq: ++_outgoingSeq,
              ts: DateTime.now().millisecondsSinceEpoch,
              data: <String, dynamic>{'resumeToken': _resumeToken},
            ),
          );
        } else {
          final token = await _joinTokenProvider!(_roomCode);
          await send(
            JoinEnvelope(
              room: _roomCode,
              from: _participantId,
              seq: ++_outgoingSeq,
              ts: DateTime.now().millisecondsSinceEpoch,
              data: <String, dynamic>{
                'token': token,
                if (_displayName != null) 'displayName': _displayName,
              },
            ),
          );
        }
        return;
      } catch (e) {
        lastError = e;
      }
    }

    if (isResume) {
      _scheduleReconnect();
    } else {
      _setState(SignalingConnectionState.unreachable);
      throw StateError('All signaling endpoints unreachable: $lastError');
    }
  }

  void _onRawFrame(dynamic raw) {
    if (_intentionallyClosed || raw is! String) return;
    try {
      final env = SignalingCodec.decode(raw);
      if (env is PongEnvelope) {
        _missedPongs = 0;
        return;
      }
      if (env is RosterEnvelope && env.resumeToken != null) {
        _resumeToken = env.resumeToken;
      }
      if (!_envelopes.isClosed) {
        _envelopes.add(env);
      }
    } catch (_) {
      // Ignore malformed frames rather than crashing the signaling pipe.
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
      if (_intentionallyClosed || _channel == null) return;
      if (_missedPongs >= maxMissedPongs) {
        _onSocketDead();
        return;
      }
      _missedPongs++;
      unawaited(
        send(
          PingEnvelope(
            room: _roomCode,
            from: _participantId,
            seq: ++_outgoingSeq,
            ts: DateTime.now().millisecondsSinceEpoch,
          ),
        ).catchError((Object _) {
          _onSocketDead();
        }),
      );
    });
  }

  void _onSocketDead() {
    if (_intentionallyClosed) return;
    _teardownSocketOnly();
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_intentionallyClosed) return;
    _reconnectTimer?.cancel();
    _reconnectAttempt++;
    if (_reconnectAttempt > maxReconnectAttempts) {
      _setState(SignalingConnectionState.unreachable);
      return;
    }
    _setState(SignalingConnectionState.reconnecting);
    _endpointIndex = (_endpointIndex + 1) % _endpoints.length;
    final delay = _backoff.delayFor(_reconnectAttempt);
    _reconnectTimer = Timer(delay, () {
      if (!_intentionallyClosed) {
        unawaited(_openCurrentEndpoint(isResume: true));
      }
    });
  }

  @override
  Future<void> send(SignalingEnvelope envelope) async {
    final ch = _channel;
    if (_intentionallyClosed || ch == null) {
      throw StateError('Signaling socket is not connected');
    }
    ch.sink.add(envelope.encode());
  }

  void _teardownSocketOnly() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    unawaited(_sub?.cancel());
    _sub = null;
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      unawaited(ch.sink.close().catchError((Object _) {}));
    }
  }

  @override
  Future<void> disconnect() async {
    _intentionallyClosed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _teardownSocketOnly();
    _setState(SignalingConnectionState.disconnected);
  }
}

