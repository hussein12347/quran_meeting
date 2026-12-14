import '../config/ice_config.dart';

/// Abstraction for fetching TURN credentials at call setup without hardcoding
/// static credentials inside the repository.
abstract interface class TurnCredentialSource {
  /// Returns short-lived TURN/TURNS [IceServer] entries, or empty if unavailable.
  Future<List<IceServer>> fetchTurnServers();
}

/// Default no-op [TurnCredentialSource] when only STUN is configured.
final class NoTurnCredentialSource implements TurnCredentialSource {
  const NoTurnCredentialSource();

  @override
  Future<List<IceServer>> fetchTurnServers() async => const <IceServer>[];
}

/// Immutable WebRTC peer-connection configuration.
final class RtcConfig {
  /// Creates an [RtcConfig].
  const RtcConfig({
    this.stunServers = defaultStunServers,
    this.turnSource = const NoTurnCredentialSource(),
    this.iceTransportPolicy = IceTransportPolicy.all,
  });

  /// Default ordered public STUN servers (Google + Cloudflare).
  static const List<IceServer> defaultStunServers = <IceServer>[
    IceServer(urls: <String>['stun:stun.l.google.com:19302']),
    IceServer(urls: <String>['stun:stun1.l.google.com:19302']),
    IceServer(urls: <String>['stun:stun.cloudflare.com:3478']),
  ];

  /// Ordered STUN servers.
  final List<IceServer> stunServers;

  /// Dynamic source for TURN servers.
  final TurnCredentialSource turnSource;

  /// `all` by default, or `relay` for privacy mode.
  final IceTransportPolicy iceTransportPolicy;

  /// Resolves the final `createPeerConnection` configuration map.
  Future<Map<String, dynamic>> toPeerConnectionConfiguration() async {
    final servers = <IceServer>[...stunServers];
    try {
      final turn = await turnSource.fetchTurnServers();
      servers.addAll(turn);
    } catch (_) {
      // Fall back to STUN-only if TURN credential fetch fails.
    }
    return <String, dynamic>{
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'iceServers': servers.map((s) => s.toMap()).toList(growable: false),
      'iceTransportPolicy':
          iceTransportPolicy == IceTransportPolicy.relay ? 'relay' : 'all',
    };
  }
}

