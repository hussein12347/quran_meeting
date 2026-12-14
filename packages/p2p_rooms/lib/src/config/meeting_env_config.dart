import 'package:flutter/foundation.dart';

import '../rtc/rtc_config.dart';
import '../signaling/signaling_client.dart';
import 'ice_config.dart';

/// Reads runtime signaling, TURN, token, and SFU endpoints from `--dart-define`
/// environment variables so no credentials or server URLs are hardcoded.
final class MeetingEnvConfig {
  /// Creates a [MeetingEnvConfig].
  const MeetingEnvConfig({
    this.signalUrls = const <Uri>[],
    this.sfuUrl,
    this.turnUrl,
    this.turnUsername,
    this.turnPassword,
    this.tokenEndpoint,
  });

  /// Loads configuration from compile-time `--dart-define` environment values:
  /// `SIGNAL_URLS` (comma-separated) or `SIGNAL_URL`, `SFU_URL`,
  /// `TURN_URL`, `TURN_USER`, `TURN_PASSWORD`, `TOKEN_ENDPOINT`.
  factory MeetingEnvConfig.fromEnvironment() {
    const rawSignalUrls = String.fromEnvironment('SIGNAL_URLS');
    const rawSignalUrl = String.fromEnvironment('SIGNAL_URL');
    const rawSfuUrl = String.fromEnvironment('SFU_URL');
    const rawTurnUrl = String.fromEnvironment('TURN_URL');
    const rawTurnUser = String.fromEnvironment('TURN_USER');
    const rawTurnPass = String.fromEnvironment('TURN_PASSWORD');
    const rawTokenEndpoint = String.fromEnvironment('TOKEN_ENDPOINT');

    final parsedSignals = <Uri>[];
    final combined = rawSignalUrls.trim().isNotEmpty
        ? rawSignalUrls.trim()
        : rawSignalUrl.trim();
    if (combined.isNotEmpty) {
      for (final part in combined.split(',')) {
        final trimmed = part.trim();
        final uri = Uri.tryParse(trimmed);
        if (uri != null &&
            (uri.scheme == 'ws' || uri.scheme == 'wss') &&
            uri.host.isNotEmpty) {
          parsedSignals.add(uri);
        }
      }
    }

    Uri? parseHttpOrWs(String raw) {
      final t = raw.trim();
      if (t.isEmpty) return null;
      final u = Uri.tryParse(t);
      return (u != null && u.hasScheme && u.host.isNotEmpty) ? u : null;
    }

    return MeetingEnvConfig(
      signalUrls: List<Uri>.unmodifiable(parsedSignals),
      sfuUrl: parseHttpOrWs(rawSfuUrl),
      turnUrl: rawTurnUrl.trim().isEmpty ? null : rawTurnUrl.trim(),
      turnUsername: rawTurnUser.trim().isEmpty ? null : rawTurnUser.trim(),
      turnPassword: rawTurnPass.trim().isEmpty ? null : rawTurnPass.trim(),
      tokenEndpoint: parseHttpOrWs(rawTokenEndpoint),
    );
  }

  /// Ordered WebSocket signaling endpoints (3+ recommended for failover).
  final List<Uri> signalUrls;

  /// Optional SFU endpoint (e.g. LiveKit `wss://...`) for >4 participants.
  final Uri? sfuUrl;

  /// Optional TURN URL (`turn:...` or `turns:...`).
  final String? turnUrl;

  /// Optional TURN username supplied via environment.
  final String? turnUsername;

  /// Optional TURN password supplied via environment.
  final String? turnPassword;

  /// Optional HTTP endpoint that mints short-lived room join tokens.
  final Uri? tokenEndpoint;

  /// Builds an [RtcConfig] wired to [EnvTurnCredentialSource].
  RtcConfig toRtcConfig({
    IceTransportPolicy iceTransportPolicy = IceTransportPolicy.all,
  }) =>
      RtcConfig(
        turnSource: EnvTurnCredentialSource(
          turnUrl: turnUrl,
          username: turnUsername,
          password: turnPassword,
        ),
        iceTransportPolicy: iceTransportPolicy,
      );

  /// Returns a [JoinTokenProvider] that refuses to ship a debug no-op token
  /// in release builds unless [customProvider] is supplied.
  JoinTokenProvider resolveJoinTokenProvider({
    JoinTokenProvider? customProvider,
  }) {
    if (customProvider != null) return customProvider;
    if (kReleaseMode) {
      return (String roomCode) => Future<String>.error(
            StateError(
              'A production JoinTokenProvider is required in release builds '
              '(configure TOKEN_ENDPOINT or pass joinToken).',
            ),
          );
    }
    return debugNoOpJoinToken;
  }
}

/// [TurnCredentialSource] backed by environment-supplied TURN parameters.
final class EnvTurnCredentialSource implements TurnCredentialSource {
  /// Creates an [EnvTurnCredentialSource].
  const EnvTurnCredentialSource({
    this.turnUrl,
    this.username,
    this.password,
  });

  final String? turnUrl;
  final String? username;
  final String? password;

  @override
  Future<List<IceServer>> fetchTurnServers() async {
    final url = turnUrl?.trim();
    final user = username?.trim();
    final pass = password?.trim();
    if (url == null ||
        url.isEmpty ||
        user == null ||
        user.isEmpty ||
        pass == null ||
        pass.isEmpty) {
      return const <IceServer>[];
    }
    return <IceServer>[
      IceServer(
        urls: <String>[url],
        username: user,
        credential: pass,
      ),
    ];
  }
}

