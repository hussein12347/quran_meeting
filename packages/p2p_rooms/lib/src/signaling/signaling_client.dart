import 'dart:async';

import 'package:flutter/foundation.dart';

import 'signaling_codec.dart';

/// Connection status of the signaling pipe itself (independent of WebRTC media).
enum SignalingConnectionState {
  /// Not yet connected or intentionally closed.
  disconnected,

  /// Initial connection or resume in progress.
  connecting,

  /// Connected and passing heartbeats.
  connected,

  /// Socket died mid-call; exponential backoff reconnect in progress.
  reconnecting,

  /// All configured signaling endpoints are unreachable.
  unreachable,
}

/// Callback that mints a short-lived room token for [roomCode].
typedef JoinTokenProvider = Future<String> Function(String roomCode);

/// Debug-only no-op [JoinTokenProvider].
///
/// Always throws [StateError] in release builds (`!kDebugMode`) so a mock token
/// provider can never be shipped in production by accident.
Future<String> debugNoOpJoinToken(String roomCode) async {
  if (!kDebugMode) {
    throw StateError(
      'debugNoOpJoinToken cannot be used in release builds. '
      'Provide a real backend JoinTokenProvider.',
    );
  }
  return 'debug-token-${SignalingCodec.normalizeRoomCode(roomCode)}';
}

/// Abstract signaling transport used by [MeetingRoom].
///
/// Signaling is strictly a small, reconnecting JSON message pipe; media never
/// flows through it.
abstract interface class MeetingSignaling {
  /// Broadcast stream of decoded, validated incoming signaling envelopes.
  Stream<SignalingEnvelope> get envelopes;

  /// Broadcast stream of signaling connection state transitions.
  Stream<SignalingConnectionState> get connectionState;

  /// Current signaling connection state.
  SignalingConnectionState get currentState;

  /// Connects to the signaling backend for [roomCode] and [localParticipantId].
  Future<void> connect({
    required String roomCode,
    required String localParticipantId,
    required JoinTokenProvider joinToken,
    String? displayName,
  });

  /// Sends an already-constructed [envelope].
  Future<void> send(SignalingEnvelope envelope);

  /// Disconnects cleanly, stops heartbeat/reconnect timers, and releases sockets.
  Future<void> disconnect();
}

