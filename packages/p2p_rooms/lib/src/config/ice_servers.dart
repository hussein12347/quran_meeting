import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../errors/p2p_exception.dart';
import 'ice_config.dart';

/// Well-known public STUN servers.
///
/// STUN only tells a device its public address. It carries no media or data,
/// but it does reveal the device's public IP to the operator, so none of
/// these is used unless the application adds it.
abstract final class PublicStun {
  /// Google's STUN servers.
  static const IceServer google = IceServer(urls: <String>[
    'stun:stun.l.google.com:19302',
    'stun:stun1.l.google.com:19302',
  ]);

  /// More Google STUN servers (useful as a fallback).
  static const IceServer googleExtra = IceServer(urls: <String>[
    'stun:stun2.l.google.com:19302',
    'stun:stun3.l.google.com:19302',
    'stun:stun4.l.google.com:19302',
  ]);

  /// Cloudflare's STUN service.
  static const IceServer cloudflare =
      IceServer(urls: <String>['stun:stun.cloudflare.com:3478']);

  /// Metered's STUN service.
  static const IceServer metered =
      IceServer(urls: <String>['stun:stun.relay.metered.ca:80']);

  /// ExpressTURN's STUN service.
  static const IceServer expressTurn =
      IceServer(urls: <String>['stun:stun.expressturn.com:3478']);

  /// Google, Cloudflare, Metered and ExpressTURN, in that order.
  static const List<IceServer> all = <IceServer>[
    google,
    cloudflare,
    metered,
    expressTurn,
  ];

  /// [all] as a ready-to-use configuration (no TURN).
  static const IceConfig config = IceConfig(servers: all);
}

/// Builders for TURN servers of hosted providers.
///
/// The credentials are always supplied by the application: this package
/// contains no account, key or shared server. Static credentials shipped in a
/// client can be extracted by anyone, so prefer short-lived credentials from
/// an [IceServerProvider] when the traffic matters.
abstract final class TurnServers {
  /// ExpressTURN (free tier available). [host] is `relay1.expressturn.com`
  /// unless your dashboard shows another one.
  static List<IceServer> expressTurn({
    required String username,
    required String credential,
    String host = 'relay1.expressturn.com',
  }) =>
      <IceServer>[
        IceServer(
          urls: <String>[
            'turn:$host:3478?transport=udp',
            'turn:$host:3478?transport=tcp',
            'turns:$host:443?transport=tcp',
          ],
          username: username,
          credential: credential,
        ),
      ];

  /// Metered TURN with a static credential from the dashboard. The ports
  /// 80 and 443 pass most corporate firewalls.
  static List<IceServer> metered({
    required String username,
    required String credential,
    String host = 'global.relay.metered.ca',
  }) =>
      <IceServer>[
        IceServer(
          urls: <String>[
            'turn:$host:80',
            'turn:$host:80?transport=tcp',
            'turn:$host:443',
            'turns:$host:443?transport=tcp',
          ],
          username: username,
          credential: credential,
        ),
      ];

  /// Any TURN server (your own coturn, for instance).
  static List<IceServer> custom({
    required List<String> urls,
    required String username,
    required String credential,
  }) =>
      <IceServer>[
        IceServer(urls: urls, username: username, credential: credential)
      ];
}

/// Supplies ICE servers at run time, so that credentials need not be
/// compiled into the application.
abstract interface class IceServerProvider {
  /// Fetches the servers. May throw; callers decide whether that is fatal.
  Future<List<IceServer>> fetch();
}

/// A fixed list.
final class StaticIceServerProvider implements IceServerProvider {
  /// Creates a provider returning [servers].
  const StaticIceServerProvider(this.servers);

  /// Servers to return.
  final List<IceServer> servers;

  @override
  Future<List<IceServer>> fetch() async => servers;
}

/// Parses the ICE server formats seen in the wild: a JSON array, or an
/// object with an `iceServers` (or `ice_servers`) array. Each entry has
/// `urls` (string or list) and optional `username` and `credential`
/// (`password` is accepted as an alias).
List<IceServer> parseIceServers(Object? json) {
  final Object? list = json is Map
      ? (json['iceServers'] ?? json['ice_servers'])
      : json;
  if (list is! List) {
    throw const P2PException(
        P2PErrorCode.invalidConfiguration, 'No ICE server list in the response');
  }
  final servers = <IceServer>[];
  for (final entry in list) {
    if (entry is! Map) continue;
    final urls = entry['urls'] ?? entry['url'];
    final urlList = <String>[
      if (urls is String) urls,
      if (urls is List)
        for (final u in urls)
          if (u is String) u,
    ];
    if (urlList.isEmpty) continue;
    final username = entry['username'];
    final credential = entry['credential'] ?? entry['password'];
    servers.add(IceServer(
      urls: urlList,
      username: username is String ? username : null,
      credential: credential is String ? credential : null,
    ));
  }
  return servers;
}

/// Downloads ICE servers from a JSON endpoint and caches them.
///
/// Works with Metered's credentials API, a Cloudflare Worker, or any server
/// that answers with the formats [parseIceServers] understands. The last good
/// answer is reused for [cacheFor], and also when a later request fails.
final class HttpIceServerProvider implements IceServerProvider {
  /// Creates a provider for [endpoint].
  HttpIceServerProvider(
    this.endpoint, {
    this.headers = const <String, String>{},
    this.timeout = const Duration(seconds: 6),
    this.cacheFor = const Duration(minutes: 30),
    http.Client? client,
  }) : _client = client;

  /// Metered's credentials endpoint. [apiKey] is Metered's own client-side
  /// key; it is sent to Metered only. Use [HttpIceServerProvider] with your
  /// own backend instead if you do not want it in the application.
  factory HttpIceServerProvider.metered({
    required String appName,
    required String apiKey,
    Duration timeout = const Duration(seconds: 6),
    http.Client? client,
  }) =>
      HttpIceServerProvider(
        Uri.https('$appName.metered.live', '/api/v1/turn/credentials',
            <String, String>{'apiKey': apiKey}),
        timeout: timeout,
        client: client,
      );

  /// Where to fetch from (must be `https`, or `http` on loopback).
  final Uri endpoint;

  /// Extra request headers (for example an authorization token).
  final Map<String, String> headers;

  /// Per-request timeout.
  final Duration timeout;

  /// How long a successful answer is reused.
  final Duration cacheFor;

  final http.Client? _client;
  List<IceServer>? _cached;
  DateTime _cachedAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  Future<List<IceServer>> fetch() async {
    final cached = _cached;
    if (cached != null && DateTime.now().difference(_cachedAt) < cacheFor) {
      return cached;
    }
    final secure = endpoint.scheme == 'https' ||
        (endpoint.scheme == 'http' &&
            (endpoint.host == 'localhost' ||
                endpoint.host == '127.0.0.1' ||
                endpoint.host == '::1'));
    if (!secure) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'ICE credentials must be fetched over https');
    }
    final client = _client ?? http.Client();
    try {
      final response =
          await client.get(endpoint, headers: headers).timeout(timeout);
      if (response.statusCode != 200) {
        throw P2PException(P2PErrorCode.signalingFailure,
            'The ICE server endpoint answered ${response.statusCode}');
      }
      final servers = parseIceServers(jsonDecode(utf8.decode(response.bodyBytes)));
      _cached = servers;
      _cachedAt = DateTime.now();
      return servers;
    } catch (error) {
      if (cached != null) return cached;
      if (error is P2PException) rethrow;
      throw P2PException(
          P2PErrorCode.signalingFailure, 'Could not fetch ICE servers',
          cause: error);
    } finally {
      if (_client == null) client.close();
    }
  }
}

/// Combines several providers. A provider that fails is skipped (and
/// reported to [onError]) so that, for example, an unreachable credentials
/// service does not prevent direct connections.
final class CompositeIceServerProvider implements IceServerProvider {
  /// Creates a provider from [providers].
  const CompositeIceServerProvider(this.providers, {this.onError});

  /// Providers, queried concurrently.
  final List<IceServerProvider> providers;

  /// Called for each failure.
  final void Function(Object error)? onError;

  @override
  Future<List<IceServer>> fetch() async {
    final results = await Future.wait(providers.map((IceServerProvider p) async {
      try {
        return await p.fetch();
      } catch (error) {
        onError?.call(error);
        return const <IceServer>[];
      }
    }));
    return <IceServer>[for (final list in results) ...list];
  }
}
