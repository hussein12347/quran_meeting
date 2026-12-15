import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../../errors/p2p_exception.dart';
import '../../util/retry_policy.dart';
import '../signaling_adapter.dart';
import '../ws/ws_connect.dart';
import 'nostr_crypto.dart';
import 'nostr_event.dart';

export 'nostr_crypto.dart' show NostrCipher, NostrSigner, Bip340Signer, AesGcmNostrCipher;

/// Opens a relay socket; replaceable in tests.
typedef NostrSocketOpener = WebSocketChannel Function(Uri uri);

/// Signaling over public Nostr relays.
///
/// Signals travel as ephemeral kind-20000 events. The content is encrypted
/// with AES-256-GCM under a random key that exists only in the invitation,
/// and the `t` tag is an HMAC of the room id under the same key that rotates
/// every 15 minutes, so relays can neither read signaling nor easily group
/// events by room. Relays are public infrastructure: availability is not
/// guaranteed, some drop ephemeral kinds or rate-limit, which is why several
/// are used at once. Nothing here is paid or keyed; the relay list is yours.
///
/// Limits: a relay still sees timing, event sizes and your IP address; the
/// room protocol's MAC and the optional security code protect integrity, not
/// anonymity.
final class NostrSignalingAdapter
    implements SignalingAdapter, ReconnectableSignaling {
  /// Creates an adapter that publishes to and reads from [relays].
  NostrSignalingAdapter({
    required this.relays,
    Uint8List? initialSecret,
    NostrSigner? signer,
    this.cipherFactory = _defaultCipher,
    this.retry = const RetryPolicy(maxAttempts: 8),
    this.connectTimeout = const Duration(seconds: 8),
    this.minConnectedRelays = 1,
    NostrSocketOpener? opener,
    Random? random,
    DateTime Function()? clock,
  })  : _secret = initialSecret,
        signer = signer ?? Bip340Signer.random(),
        _opener = opener ?? ((Uri u) => openWebSocket(u)),
        _random = random ?? Random.secure(),
        _clock = clock ?? DateTime.now {
    if (relays.isEmpty) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'At least one Nostr relay is required');
    }
    for (final relay in relays) {
      if (relay.scheme != 'wss' && relay.scheme != 'ws') {
        throw P2PException(P2PErrorCode.invalidConfiguration,
            'Relay must use ws:// or wss://: $relay');
      }
    }
  }

  /// Relay URLs (host side; joiners prefer the list in the invitation).
  final List<Uri> relays;

  /// Event signer.
  final NostrSigner signer;

  /// Builds the content cipher.
  final NostrCipherFactory cipherFactory;

  /// Reconnection policy per relay.
  final RetryPolicy retry;

  /// Timeout for the first relay to connect.
  final Duration connectTimeout;

  /// Relays that must be connected before [connect] completes.
  final int minConnectedRelays;

  final NostrSocketOpener _opener;
  final Random _random;
  final DateTime Function() _clock;

  final StreamController<SignalingMessage> _messages =
      StreamController<SignalingMessage>.broadcast();
  final List<_RelayLink> _links = <_RelayLink>[];
  final Map<String, int> _seen = <String, int>{};
  final List<_Queued> _queue = <_Queued>[];
  final List<_Queued> _recent = <_Queued>[];
  Timer? _epochTimer;
  Timer? _sweepTimer;
  Uint8List? _secret;
  NostrCipher? _cipher;
  String _roomId = '';
  String _selfId = '';
  List<Uri> _activeRelays = const <Uri>[];
  bool _closed = true;

  static NostrCipher _defaultCipher(Uint8List secret, String roomId) =>
      AesGcmNostrCipher(secret, roomId);

  @override
  SignalingCapabilities get capabilities => const SignalingCapabilities(
        canReachAnyPeer: true,
        supportsBroadcast: true,
        supportsTrickleIce: true,
      );

  @override
  Map<String, dynamic> get invitationHints {
    final secret = _secret ?? (_secret = _randomBytes(32));
    return <String, dynamic>{
      'k': base64Url.encode(secret).replaceAll('=', ''),
      'r': <String>[for (final r in (_activeRelays.isEmpty ? relays : _activeRelays)) r.toString()],
    };
  }

  @override
  Stream<SignalingMessage> get messages => _messages.stream;

  @override
  Future<void> connect(SignalingSession session) async {
    await disconnect();
    _closed = false;
    _roomId = session.roomId;
    _selfId = session.selfId;
    final hinted = session.hints['k'];
    if (session.isHost) {
      _secret ??= _randomBytes(32);
    } else if (_secret == null) {
      if (hinted is! String) {
        throw const P2PException(P2PErrorCode.invalidConfiguration,
            'Invitation carries no Nostr key');
      }
      try {
        _secret = Uint8List.fromList(base64Url.decode(base64Url.normalize(hinted)));
      } catch (_) {
        throw const P2PException(P2PErrorCode.invalidConfiguration,
            'Invitation Nostr key is malformed');
      }
      if (_secret!.length != 32) {
        throw const P2PException(P2PErrorCode.invalidConfiguration,
            'Invitation Nostr key has the wrong length');
      }
    }
    final hintedRelays = session.hints['r'];
    _activeRelays = <Uri>[
      if (!session.isHost && hintedRelays is List)
        for (final r in hintedRelays.take(8))
          if (r is String && Uri.tryParse(r) != null && (r.startsWith('wss://') || r.startsWith('ws://')))
            Uri.parse(r),
    ];
    if (_activeRelays.isEmpty) _activeRelays = List<Uri>.of(relays);
    _cipher = cipherFactory(_secret!, _roomId);

    for (final relay in _activeRelays) {
      final link = _RelayLink(this, relay);
      _links.add(link);
      unawaited(link.start());
    }
    _epochTimer = Timer.periodic(const Duration(minutes: 1), (_) => _checkEpoch());
    _sweepTimer = Timer.periodic(const Duration(minutes: 2), (_) => _sweep());

    final deadline = _clock().add(connectTimeout);
    while (_links.where((l) => l.ready).length < minConnectedRelays) {
      if (_closed) {
        throw const P2PException(P2PErrorCode.signalingFailure, 'Closed while connecting');
      }
      if (_clock().isAfter(deadline)) {
        await disconnect();
        throw const P2PException(P2PErrorCode.signalingFailure,
            'No Nostr relay could be reached');
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  @override
  Future<void> sendSignal(String targetId, Map<String, dynamic> signal) async {
    final cipher = _cipher;
    if (_closed || cipher == null) {
      throw const P2PException(
          P2PErrorCode.signalingFailure, 'Signaling adapter is not connected');
    }
    final plain = jsonEncode(<String, dynamic>{'f': _selfId, 't': targetId, 's': signal});
    final content = await cipher.encrypt(plain);
    final tag = nostrRoomTag(_secret!, _roomId, nostrEpoch(_clock().toUtc()));
    final createdAt = _clock().millisecondsSinceEpoch ~/ 1000;
    final tags = <List<String>>[<String>['t', tag]];
    final id = computeNostrEventId(
        pubkey: signer.publicKey,
        createdAt: createdAt,
        kind: nostrEphemeralKind,
        tags: tags,
        content: content);
    final event = NostrEvent(
      id: id,
      pubkey: signer.publicKey,
      createdAt: createdAt,
      kind: nostrEphemeralKind,
      tags: tags,
      content: content,
      sig: await signer.sign(id),
    );
    _seen[event.id] = createdAt;
    final message = nostrEventMessage(event);
    final ready = _links.where((l) => l.ready).toList();
    if (ready.isEmpty) {
      if (_queue.length >= 64) _queue.removeAt(0);
      _queue.add(_Queued(message, _clock()));
      return;
    }
    for (final link in ready) {
      link.send(message);
    }
    // Relays that are still reconnecting get the message once they are up,
    // so a signal is not lost when the only "ready" socket was half-open.
    if (ready.length < _links.length) {
      _recent.add(_Queued(message, _clock()));
      if (_recent.length > 64) _recent.removeAt(0);
    }
  }

  /// Replaces every relay socket with a fresh one.
  ///
  /// After a network change the old sockets are often half-open: writes
  /// succeed locally but never reach the relay, and the ping timeout takes
  /// a while to notice. Signals sent while no relay is ready are queued and
  /// flushed as soon as one reconnects.
  @override
  Future<void> reconnect() async {
    if (_closed) return;
    final old = List<_RelayLink>.of(_links);
    _links.clear();
    for (final link in old) {
      unawaited(link.stop().catchError((Object _) {}));
    }
    for (final relay in _activeRelays) {
      final link = _RelayLink(this, relay);
      _links.add(link);
      unawaited(link.start());
    }
    // Wait briefly for at least minConnectedRelays sockets to open so the
    // immediate ICE restart offer/request goes out on a live socket instead
    // of queueing into an empty pool.
    final deadline = _clock().add(const Duration(seconds: 2));
    while (_links.where((l) => l.ready).length < minConnectedRelays &&
        !_closed &&
        _clock().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  @override
  Future<void> disconnect() async {
    _closed = true;
    _epochTimer?.cancel();
    _sweepTimer?.cancel();
    _epochTimer = null;
    _sweepTimer = null;
    final links = List<_RelayLink>.of(_links);
    _links.clear();
    for (final link in links) {
      await link.stop();
    }
    _queue.clear();
    _recent.clear();
    _seen.clear();
    _cipher = null;
  }

  // ------------------------------------------------------------------ internals

  List<String> _currentTags() {
    final epoch = nostrEpoch(_clock().toUtc());
    return <String>[
      for (final e in <int>[epoch - 1, epoch, epoch + 1]) nostrRoomTag(_secret!, _roomId, e)
    ];
  }

  Map<String, dynamic> _filter() => <String, dynamic>{
        'kinds': <int>[nostrEphemeralKind],
        '#t': _currentTags(),
        'since': _clock().millisecondsSinceEpoch ~/ 1000 - 60,
      };

  int _subscribedEpoch = -1;

  void _checkEpoch() {
    final epoch = nostrEpoch(_clock().toUtc());
    if (epoch == _subscribedEpoch) return;
    for (final link in _links) {
      link.subscribe();
    }
  }

  void _sweep() {
    final cutoff = _clock().millisecondsSinceEpoch ~/ 1000 - 600;
    _seen.removeWhere((String _, int t) => t < cutoff);
    final stale = _clock().subtract(const Duration(seconds: 30));
    _queue.removeWhere((q) => q.at.isBefore(stale));
    _recent.removeWhere((q) => q.at.isBefore(stale));
  }

  /// Sends recent messages to a relay that just (re)connected.
  void _replayRecent(_RelayLink link) {
    final fresh = _clock().subtract(const Duration(seconds: 20));
    _recent.removeWhere((q) => q.at.isBefore(fresh));
    for (final q in _recent) {
      link.send(q.message);
    }
  }

  void _flushQueue() {
    if (_queue.isEmpty) return;
    final pending = List<_Queued>.of(_queue);
    _queue.clear();
    for (final q in pending) {
      for (final link in _links.where((l) => l.ready)) {
        link.send(q.message);
      }
    }
  }

  Future<void> _onEvent(NostrEvent event) async {
    final cipher = _cipher;
    if (cipher == null || event.kind != nostrEphemeralKind) return;
    if (_seen.containsKey(event.id)) return;
    if (!event.topicTags.any(_currentTags().contains)) return;
    if (event.pubkey == signer.publicKey) return;
    if (!event.hasValidId || !verifyNostrSignature(event.pubkey, event.id, event.sig)) return;
    final now = _clock().millisecondsSinceEpoch ~/ 1000;
    if ((now - event.createdAt).abs() > 600) return;
    _seen[event.id] = event.createdAt;
    final plain = await cipher.decrypt(event.content);
    if (plain == null || _closed) return;
    try {
      final map = jsonDecode(plain);
      if (map is! Map) return;
      final from = map['f'];
      final to = map['t'];
      final signal = map['s'];
      if (from is! String || to is! String || signal is! Map) return;
      if (from == _selfId) return;
      if (to != _selfId && to != SignalingAdapter.broadcastTarget) return;
      if (!_messages.isClosed) {
        _messages.add(SignalingMessage(
            senderId: from, signal: Map<String, dynamic>.from(signal)));
      }
    } catch (_) {
      // Foreign or corrupt content is ignored.
    }
  }

  Uint8List _randomBytes(int n) =>
      Uint8List.fromList(List<int>.generate(n, (_) => _random.nextInt(256)));
}

final class _Queued {
  _Queued(this.message, this.at);

  final String message;
  final DateTime at;
}

final class _RelayLink {
  _RelayLink(this._owner, this.uri);

  final NostrSignalingAdapter _owner;
  final Uri uri;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _retryTimer;
  Timer? _ping;
  bool ready = false;
  bool _stopped = false;
  int _attempt = 0;
  String _subId = '';

  Future<void> start() async {
    if (_stopped) return;
    try {
      final channel = _owner._opener(uri);
      _channel = channel;
      await channel.ready.timeout(_owner.connectTimeout);
      if (_stopped) {
        await channel.sink.close();
        return;
      }
      _sub = channel.stream.listen(_onData,
          onDone: _lost, onError: (Object _) => _lost(), cancelOnError: true);
      ready = true;
      _attempt = 0;
      subscribe();
      _owner._replayRecent(this);
      _owner._flushQueue();
      _ping?.cancel();
      // Re-send the subscription periodically: cheap keep-alive that also
      // survives relays that silently drop idle subscriptions.
      _ping = Timer.periodic(const Duration(seconds: 45), (_) => subscribe());
    } catch (_) {
      _lost();
    }
  }

  void subscribe() {
    if (!ready) return;
    final old = _subId;
    _subId = 'p2p${_owner._random.nextInt(1 << 30).toRadixString(36)}';
    _owner._subscribedEpoch = nostrEpoch(_owner._clock().toUtc());
    send(nostrReq(_subId, _owner._filter()));
    if (old.isNotEmpty) send(nostrClose(old));
  }

  void send(String message) {
    try {
      _channel?.sink.add(message);
    } catch (_) {
      _lost();
    }
  }

  void _onData(dynamic data) {
    if (data is! String) return;
    try {
      final decoded = jsonDecode(data);
      if (decoded is! List || decoded.length < 3) return;
      if (decoded[0] != 'EVENT') return;
      final event = NostrEvent.tryParse(decoded[2]);
      if (event != null) unawaited(_owner._onEvent(event));
    } catch (_) {}
  }

  void _lost() {
    ready = false;
    _ping?.cancel();
    _sub?.cancel();
    _sub = null;
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    if (_stopped) return;
    _attempt++;
    final cap = _owner.retry.maxAttempts <= 0 ? 0 : _attempt;
    if (cap == 0) return;
    final rawDelay = _owner.retry.delayFor(min(_attempt, 10), random: _owner._random);
    final delay = rawDelay > const Duration(seconds: 3)
        ? const Duration(seconds: 3)
        : rawDelay;
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, start);
  }

  Future<void> stop() async {
    _stopped = true;
    ready = false;
    _ping?.cancel();
    _retryTimer?.cancel();
    await _sub?.cancel();
    try {
      await _channel?.sink.close();
    } catch (_) {}
  }
}
