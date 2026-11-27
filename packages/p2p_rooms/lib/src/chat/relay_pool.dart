import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../errors/p2p_exception.dart';
import '../signaling/nostr/nostr_crypto.dart';
import '../signaling/nostr/nostr_event.dart';
import '../signaling/ws/ws_connect.dart';
import '../util/retry_policy.dart';

/// Opens a relay socket; replaceable in tests.
typedef RelaySocketOpener = WebSocketChannel Function(Uri uri);

/// Outcome of publishing one event.
final class PublishResult {
  /// Creates a result.
  const PublishResult(this.accepted, this.rejected);

  /// Relays that acknowledged the event.
  final List<Uri> accepted;

  /// Relays that refused it, with their reason.
  final Map<Uri, String> rejected;

  /// At least one relay stored or accepted the event.
  bool get ok => accepted.isNotEmpty;
}

/// A live subscription.
final class RelaySubscription {
  RelaySubscription._(this._pool, this.id);

  final RelayPool _pool;

  /// Subscription id.
  final String id;

  /// Stops the subscription on every relay.
  void close() => _pool._unsubscribe(id);
}

/// Produces the filters of a subscription; called again on every reconnect.
typedef RelayFilters = List<Map<String, dynamic>> Function();

/// A small Nostr client: several relays, automatic reconnection, replay of
/// subscriptions, NIP-42 authentication, publish acknowledgements.
///
/// The pool never persists anything and never talks to a relay you did not
/// list (plus the recipient relays the caller passes to [publish]/[query]).
final class RelayPool {
  /// Creates a pool for [relays].
  RelayPool({
    required List<Uri> relays,
    this.authSigner,
    this.retry = const RetryPolicy(maxAttempts: 1000, maxDelay: Duration(seconds: 60)),
    this.connectTimeout = const Duration(seconds: 8),
    RelaySocketOpener? opener,
    Random? random,
    DateTime Function()? clock,
  })  : _relays = List<Uri>.unmodifiable(relays),
        _opener = opener ?? ((Uri u) => openWebSocket(u)),
        _random = random ?? Random.secure(),
        _clock = clock ?? DateTime.now;

  /// Signs NIP-42 AUTH challenges when a relay asks (many relays require it
  /// before serving gift wraps). Without it such relays stay unusable.
  final NostrSigner? authSigner;

  /// Reconnect policy.
  final RetryPolicy retry;

  /// Connect timeout.
  final Duration connectTimeout;

  final List<Uri> _relays;
  final RelaySocketOpener _opener;
  final Random _random;
  final DateTime Function() _clock;

  final Map<Uri, _Link> _links = <Uri, _Link>{};
  final Map<String, _Sub> _subs = <String, _Sub>{};
  final StreamController<Uri> _ready = StreamController<Uri>.broadcast();
  bool _started = false;
  int _subCounter = 0;

  /// Configured relays.
  List<Uri> get relays => _relays;

  /// Emits a relay's address every time it (re)connects.
  Stream<Uri> get onRelayReady => _ready.stream;

  /// Relays that are connected right now.
  List<Uri> get connected => <Uri>[
        for (final link in _links.values)
          if (link.ready) link.uri
      ];

  /// Whether at least one relay is connected.
  bool get isConnected => _links.values.any((_Link l) => l.ready);

  /// Starts connecting; returns immediately (connections come up in the
  /// background, so the app works offline).
  void start() {
    if (_started) return;
    _started = true;
    for (final uri in _relays) {
      _ensureLink(uri, persistent: true);
    }
  }

  /// Closes everything.
  Future<void> stop() async {
    _started = false;
    final links = List<_Link>.of(_links.values);
    _links.clear();
    _subs.clear();
    for (final link in links) {
      await link.stop();
    }
  }

  _Link _ensureLink(Uri uri, {required bool persistent}) {
    final existing = _links[uri];
    if (existing != null) return existing;
    final link = _Link(this, uri, persistent: persistent);
    _links[uri] = link;
    unawaited(link.start());
    return link;
  }

  /// Subscribes with filters recomputed on every (re)connect, so `since`
  /// can follow the last synchronisation time.
  RelaySubscription subscribe(
    RelayFilters filters, {
    required void Function(Map<String, dynamic> event, Uri relay) onEvent,
    void Function(Uri relay)? onEose,
  }) {
    final id = 's${_subCounter++}';
    _subs[id] = _Sub(filters, onEvent, onEose);
    for (final link in _links.values.where((_Link l) => l.ready)) {
      link.sendReq(id, _subs[id]!);
    }
    return RelaySubscription._(this, id);
  }

  void _unsubscribe(String id) {
    if (_subs.remove(id) == null) return;
    for (final link in _links.values.where((_Link l) => l.ready)) {
      link.send(nostrClose(id));
    }
  }

  /// Publishes [event]. Resolves when at least one relay acknowledged it, all
  /// answered, or [timeout] passed, whichever is first. Relays in [extra]
  /// (for example the recipient's inbox relays) are used temporarily.
  Future<PublishResult> publish(
    Map<String, dynamic> event, {
    Iterable<Uri> extra = const <Uri>[],
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final id = event['id'];
    if (id is! String) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'Event has no id');
    }
    final targets = <Uri>{..._relays, ...extra};
    final accepted = <Uri>[];
    final rejected = <Uri, String>{};
    final temps = <_Link>[];
    final waits = <Future<void>>[];
    final firstOk = Completer<void>();
    for (final uri in targets) {
      var link = _links[uri];
      if (link == null) {
        link = _Link(this, uri, persistent: false);
        temps.add(link);
        unawaited(link.start());
      }
      final target = link;
      waits.add(() async {
        final ready = await target.waitReady(timeout);
        if (!ready) {
          rejected[uri] = 'not connected';
          return;
        }
        final answer = await target.publish(id, jsonEncode(<Object>['EVENT', event]), timeout);
        if (answer.$1) {
          accepted.add(uri);
          if (!firstOk.isCompleted) firstOk.complete();
        } else {
          rejected[uri] = answer.$2;
        }
      }());
    }
    await Future.any<void>(<Future<void>>[
      firstOk.future,
      Future.wait<void>(waits).then((_) {}),
    ]);
    // Let stragglers finish in the background, then drop temporary links.
    unawaited(Future.wait<void>(waits).whenComplete(() {
      for (final t in temps) {
        unawaited(t.stop());
      }
    }));
    return PublishResult(List<Uri>.of(accepted), Map<Uri, String>.of(rejected));
  }

  /// One-shot query: collects events until every contacted relay sent EOSE
  /// or [timeout] passes. Relays in [extra] are used temporarily.
  Future<List<Map<String, dynamic>>> query(
    List<Map<String, dynamic>> filters, {
    Iterable<Uri> extra = const <Uri>[],
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final collected = <String, Map<String, dynamic>>{};
    final targets = <Uri>{..._relays, ...extra};
    final temps = <_Link>[];
    final done = <Future<void>>[];
    for (final uri in targets) {
      var link = _links[uri];
      if (link == null) {
        link = _Link(this, uri, persistent: false);
        temps.add(link);
        unawaited(link.start());
      }
      final target = link;
      done.add(() async {
        if (!await target.waitReady(timeout)) return;
        await target.oneShot(filters, timeout, (Map<String, dynamic> e) {
          final id = e['id'];
          if (id is String) collected[id] = e;
        });
      }());
    }
    await Future.wait<void>(done);
    for (final t in temps) {
      unawaited(t.stop());
    }
    return collected.values.toList();
  }

  // -------------------------------------------------------------- link hooks

  void _linkReady(_Link link) {
    for (final entry in _subs.entries) {
      link.sendReq(entry.key, entry.value);
    }
    if (link.persistent && !_ready.isClosed) _ready.add(link.uri);
  }

  void _deliver(String subId, Map<String, dynamic> event, Uri relay) {
    _subs[subId]?.onEvent(event, relay);
  }

  void _eose(String subId, Uri relay) => _subs[subId]?.onEose?.call(relay);
}

final class _Sub {
  _Sub(this.filters, this.onEvent, this.onEose);

  final RelayFilters filters;
  final void Function(Map<String, dynamic>, Uri) onEvent;
  final void Function(Uri)? onEose;
}

final class _Link {
  _Link(this._pool, this.uri, {required this.persistent});

  final RelayPool _pool;
  final Uri uri;
  final bool persistent;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _retry;
  Timer? _keepAlive;
  bool ready = false;
  bool _stopped = false;
  int _attempt = 0;
  String? _authId;
  final Map<String, Completer<(bool, String)>> _acks = <String, Completer<(bool, String)>>{};
  final Map<String, void Function(Map<String, dynamic>)> _oneShots = <String, void Function(Map<String, dynamic>)>{};
  final Map<String, Completer<void>> _oneShotDone = <String, Completer<void>>{};
  final List<Completer<void>> _readyWaiters = <Completer<void>>[];

  Future<void> start() async {
    if (_stopped) return;
    try {
      final channel = _pool._opener(uri);
      _channel = channel;
      await channel.ready.timeout(_pool.connectTimeout);
      if (_stopped) {
        await channel.sink.close();
        return;
      }
      _sub = channel.stream.listen(_onData,
          onDone: _lost, onError: (Object _) => _lost(), cancelOnError: true);
      ready = true;
      _attempt = 0;
      for (final waiter in _readyWaiters) {
        if (!waiter.isCompleted) waiter.complete();
      }
      _readyWaiters.clear();
      _pool._linkReady(this);
      if (persistent) {
        _keepAlive?.cancel();
        _keepAlive = Timer.periodic(const Duration(seconds: 50), (_) {
          // Re-sending the subscriptions doubles as a cheap keep-alive and
          // recovers relays that silently dropped them.
          for (final entry in _pool._subs.entries) {
            sendReq(entry.key, entry.value);
          }
        });
      }
    } catch (_) {
      _lost();
    }
  }

  Future<bool> waitReady(Duration timeout) async {
    if (ready) return true;
    final waiter = Completer<void>();
    _readyWaiters.add(waiter);
    try {
      await waiter.future.timeout(timeout);
      return ready;
    } on TimeoutException {
      return false;
    }
  }

  void sendReq(String id, _Sub sub) {
    send(jsonEncode(<Object>['REQ', id, ...sub.filters()]));
  }

  void send(String message) {
    try {
      _channel?.sink.add(message);
    } catch (_) {
      _lost();
    }
  }

  Future<(bool, String)> publish(String eventId, String message, Duration timeout) async {
    final completer = Completer<(bool, String)>();
    _acks[eventId] = completer;
    send(message);
    try {
      var result = await completer.future.timeout(timeout);
      if (!result.$1 && result.$2.startsWith('auth-required') && _pool.authSigner != null) {
        // Authenticate, then retry once.
        await Future<void>.delayed(const Duration(milliseconds: 800));
        final retry = Completer<(bool, String)>();
        _acks[eventId] = retry;
        send(message);
        result = await retry.future.timeout(timeout);
      }
      return result;
    } on TimeoutException {
      return (false, 'timeout');
    } finally {
      _acks.remove(eventId);
    }
  }

  Future<void> oneShot(List<Map<String, dynamic>> filters, Duration timeout,
      void Function(Map<String, dynamic>) onEvent) async {
    final id = 'q${_pool._random.nextInt(1 << 30).toRadixString(36)}';
    final done = Completer<void>();
    _oneShots[id] = onEvent;
    _oneShotDone[id] = done;
    send(jsonEncode(<Object>['REQ', id, ...filters]));
    try {
      await done.future.timeout(timeout);
    } on TimeoutException {
      // Return what arrived.
    } finally {
      _oneShots.remove(id);
      _oneShotDone.remove(id);
      send(nostrClose(id));
    }
  }

  void _onData(dynamic data) {
    if (data is! String) return;
    try {
      final message = jsonDecode(data);
      if (message is! List || message.isEmpty) return;
      switch (message[0]) {
        case 'EVENT':
          if (message.length < 3 || message[2] is! Map) return;
          final event = Map<String, dynamic>.from(message[2] as Map);
          final subId = message[1] as String;
          final one = _oneShots[subId];
          if (one != null) {
            one(event);
          } else {
            _pool._deliver(subId, event, uri);
          }
        case 'EOSE':
          final subId = message[1] as String;
          final done = _oneShotDone[subId];
          if (done != null) {
            if (!done.isCompleted) done.complete();
          } else {
            _pool._eose(subId, uri);
          }
        case 'OK':
          if (message.length >= 3) {
            final completer = _acks[message[1] as String];
            if (completer != null && !completer.isCompleted) {
              completer.complete((message[2] == true, message.length > 3 ? '${message[3]}' : ''));
            }
          }
        case 'AUTH':
          if (message.length >= 2 && message[1] is String) {
            unawaited(_authenticate(message[1] as String));
          }
        default:
          break;
      }
    } catch (_) {
      // Ignore malformed relay traffic.
    }
  }

  Future<void> _authenticate(String challenge) async {
    final signer = _pool.authSigner;
    if (signer == null || challenge == _authId) return;
    _authId = challenge;
    final tags = <List<String>>[
      <String>['relay', uri.toString()],
      <String>['challenge', challenge],
    ];
    final createdAt = _pool._clock().millisecondsSinceEpoch ~/ 1000;
    final id = computeNostrEventId(
        pubkey: signer.publicKey, createdAt: createdAt, kind: 22242, tags: tags, content: '');
    final sig = await signer.sign(id);
    send(jsonEncode(<Object>[
      'AUTH',
      <String, dynamic>{
        'id': id,
        'pubkey': signer.publicKey,
        'created_at': createdAt,
        'kind': 22242,
        'tags': tags,
        'content': '',
        'sig': sig,
      }
    ]));
  }

  void _lost() {
    ready = false;
    _keepAlive?.cancel();
    _sub?.cancel();
    _sub = null;
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    for (final completer in _acks.values) {
      if (!completer.isCompleted) completer.complete((false, 'disconnected'));
    }
    for (final done in _oneShotDone.values) {
      if (!done.isCompleted) done.complete();
    }
    if (_stopped || !persistent) return;
    _attempt++;
    _retry?.cancel();
    _retry = Timer(
        _pool.retry.delayFor(min(_attempt, 12), random: _pool._random), start);
  }

  Future<void> stop() async {
    _stopped = true;
    ready = false;
    _retry?.cancel();
    _keepAlive?.cancel();
    await _sub?.cancel();
    for (final waiter in _readyWaiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
    try {
      await _channel?.sink.close();
    } catch (_) {}
  }
}
