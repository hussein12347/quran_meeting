import '../errors/p2p_exception.dart';

/// A STUN or TURN server.
final class IceServer {
  /// Creates a server entry.
  const IceServer({required this.urls, this.username, this.credential});

  /// `stun:` / `turn:` / `turns:` URLs.
  final List<String> urls;

  /// TURN user name.
  final String? username;

  /// TURN credential.
  final String? credential;

  /// Map in the format expected by `createPeerConnection`.
  Map<String, dynamic> toMap() => <String, dynamic>{
        'urls': urls,
        if (username != null) 'username': username,
        if (credential != null) 'credential': credential,
      };
}

/// Which candidate types may be used.
enum IceTransportPolicy {
  /// Host, server-reflexive and relayed candidates.
  all,

  /// Only relayed candidates (forces TURN, hides local addresses).
  relay,
}

/// ICE configuration. The default uses no external server at all.
final class IceConfig {
  /// Creates a configuration.
  const IceConfig({
    this.servers = const <IceServer>[],
    this.transportPolicy = IceTransportPolicy.all,
    this.gatheringTimeout = const Duration(seconds: 8),
    this.relayFallbackAfter = 2,
  });

  /// Optional public STUN servers operated by Google.
  ///
  /// Using them discloses the device's public IP address to that operator.
  static const IceConfig publicStun = IceConfig(servers: <IceServer>[
    IceServer(urls: <String>[
      'stun:stun.l.google.com:19302',
      'stun:stun1.l.google.com:19302',
    ]),
  ]);

  /// STUN and TURN servers.
  final List<IceServer> servers;

  /// Candidate policy.
  final IceTransportPolicy transportPolicy;

  /// Maximum wait for ICE gathering when trickle ICE is not available.
  final Duration gatheringTimeout;

  /// After this many failed attempts to (re)connect a participant with the
  /// normal candidate policy, the next attempt uses [IceTransportPolicy.relay]
  /// so that the TURN server carries the data. Direct paths are always tried
  /// first, which keeps relay traffic (and its cost) to the cases that need
  /// it. 0 disables the fallback; it has no effect without a TURN server.
  final int relayFallbackAfter;

  /// Copy with some fields replaced.
  IceConfig copyWith({
    List<IceServer>? servers,
    IceTransportPolicy? transportPolicy,
    Duration? gatheringTimeout,
    int? relayFallbackAfter,
  }) =>
      IceConfig(
        servers: servers ?? this.servers,
        transportPolicy: transportPolicy ?? this.transportPolicy,
        gatheringTimeout: gatheringTimeout ?? this.gatheringTimeout,
        relayFallbackAfter: relayFallbackAfter ?? this.relayFallbackAfter,
      );

  /// This configuration with [extra] appended (duplicates by URL set are
  /// dropped).
  IceConfig withServers(Iterable<IceServer> extra) {
    final seen = <String>{
      for (final server in servers) server.urls.join(',')
    };
    final merged = <IceServer>[...servers];
    for (final server in extra) {
      if (seen.add(server.urls.join(','))) merged.add(server);
    }
    return copyWith(servers: merged);
  }

  /// The configuration to use for the next attempt after [failedAttempts]
  /// failures: relay-only once [relayFallbackAfter] is reached and a TURN
  /// server exists.
  IceConfig forAttempt(int failedAttempts) {
    if (relayFallbackAfter > 0 &&
        failedAttempts >= relayFallbackAfter &&
        hasTurn &&
        transportPolicy != IceTransportPolicy.relay) {
      return copyWith(transportPolicy: IceTransportPolicy.relay);
    }
    return this;
  }

  /// Whether any TURN server is configured.
  bool get hasTurn => servers.any((IceServer s) =>
      s.urls.any((String u) => u.startsWith('turn:') || u.startsWith('turns:')));

  /// Throws [P2PException] when the configuration is invalid.
  void validate() {
    for (final server in servers) {
      if (server.urls.isEmpty) {
        throw const P2PException(
            P2PErrorCode.invalidConfiguration, 'ICE server without URLs');
      }
      for (final url in server.urls) {
        final ok = RegExp(r'^(stun|stuns|turn|turns):[^\s]+$').hasMatch(url);
        if (!ok) {
          throw P2PException(
              P2PErrorCode.invalidConfiguration, 'Invalid ICE URL: $url');
        }
        final isTurn = url.startsWith('turn');
        if (isTurn && (server.username == null || server.credential == null)) {
          throw P2PException(P2PErrorCode.invalidConfiguration,
              'TURN server $url requires username and credential');
        }
      }
    }
    if (transportPolicy == IceTransportPolicy.relay && !hasTurn) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'Relay-only policy requires a TURN server');
    }
    if (relayFallbackAfter < 0 || relayFallbackAfter > 10) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'relayFallbackAfter must be 0..10');
    }
    if (gatheringTimeout <= Duration.zero) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'gatheringTimeout must be positive');
    }
  }

  /// Configuration map for `createPeerConnection`.
  Map<String, dynamic> toRtcConfiguration() => <String, dynamic>{
        'iceServers': servers.map((IceServer s) => s.toMap()).toList(),
        'iceTransportPolicy':
            transportPolicy == IceTransportPolicy.relay ? 'relay' : 'all',
        'sdpSemantics': 'unified-plan',
      };
}
