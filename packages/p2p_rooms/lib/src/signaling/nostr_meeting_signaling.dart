import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'nostr/nostr_signaling_adapter.dart';
import 'signaling_adapter.dart';
import 'signaling_client.dart';
import 'signaling_codec.dart';

/// Bridges [NostrSignalingAdapter] (serverless public Nostr relays) to the
/// restructured [MeetingSignaling] interface used by [MeetingRoom].
///
/// This allows the v2 [MeetingRoom] engine to run without a dedicated WSS
/// signaling server using the same encrypted kind-20000 Nostr relay transport
/// already used by the application.
final class NostrMeetingSignaling implements MeetingSignaling {
  /// Creates a [NostrMeetingSignaling] from [relays] and a shared room [secret],
  /// or wraps an existing [SignalingAdapter] (useful for tests).
  NostrMeetingSignaling({
    List<Uri>? relays,
    Uint8List? secret,
    SignalingAdapter? adapter,
    this.isHost = false,
  }) : _adapter = adapter ??
            NostrSignalingAdapter(
              relays: relays ??
                  (throw ArgumentError('relays or adapter must be provided')),
              initialSecret: secret,
            );

  final SignalingAdapter _adapter;

  /// Whether the local participant created the room.
  final bool isHost;

  final StreamController<SignalingEnvelope> _envelopes =
      StreamController<SignalingEnvelope>.broadcast();
  final StreamController<SignalingConnectionState> _states =
      StreamController<SignalingConnectionState>.broadcast();

  StreamSubscription<SignalingMessage>? _msgSub;
  SignalingConnectionState _state = SignalingConnectionState.disconnected;
  String _roomCode = '';
  String _selfId = '';
  String? _displayName;
  int _seq = 0;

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
    _roomCode = roomCode;
    _selfId = localParticipantId;
    _displayName = displayName;
    _setState(SignalingConnectionState.connecting);

    // Invoke joinToken to honor the auth seam before opening Nostr relays.
    await joinToken(roomCode);

    await _msgSub?.cancel();
    _msgSub = _adapter.messages.listen(_onMessage);

    try {
      await _adapter.connect(
        SignalingSession(
          roomId: roomCode,
          selfId: localParticipantId,
          isHost: isHost,
        ),
      );
      _setState(SignalingConnectionState.connected);
      await send(
        JoinEnvelope(
          room: _roomCode,
          from: _selfId,
          seq: ++_seq,
          ts: DateTime.now().millisecondsSinceEpoch,
          data: <String, dynamic>{
            if (_displayName != null) 'displayName': _displayName,
          },
        ),
      );
    } catch (_) {
      _setState(SignalingConnectionState.unreachable);
      rethrow;
    }
  }

  void _onMessage(SignalingMessage msg) {
    final raw = msg.signal['v2'];
    if (raw is! Map) return;
    try {
      final env = SignalingCodec.decode(jsonEncode(raw));
      if (env.from == _selfId) return;
      if (env.to != null && env.to != _selfId) return;
      if (!_envelopes.isClosed) {
        _envelopes.add(env);
      }
      // Reply to a peer's broadcast JoinEnvelope with our own JoinEnvelope
      // so peers that joined earlier discover us symmetrically over Nostr.
      if (env is JoinEnvelope && env.to == null) {
        unawaited(
          send(
            JoinEnvelope(
              room: _roomCode,
              from: _selfId,
              to: env.from,
              seq: ++_seq,
              ts: DateTime.now().millisecondsSinceEpoch,
              data: <String, dynamic>{
                if (_displayName != null) 'displayName': _displayName,
              },
            ),
          ).catchError((Object _) {}),
        );
      }
    } catch (_) {
      // Ignore non-v2 or malformed envelopes on shared relays.
    }
  }

  @override
  Future<void> send(SignalingEnvelope envelope) async {
    final target = envelope.to ?? SignalingAdapter.broadcastTarget;
    await _adapter.sendSignal(
      target,
      <String, dynamic>{'v2': envelope.toJson()},
    );
  }

  @override
  Future<void> disconnect() async {
    await _msgSub?.cancel();
    _msgSub = null;
    await _adapter.disconnect();
    _setState(SignalingConnectionState.disconnected);
  }
}

