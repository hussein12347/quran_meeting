import 'dart:async';
import 'dart:convert';

import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// An in-process Nostr relay that stores events (like a real relay would),
/// replays them to new subscriptions and forwards live events. It can be
/// switched off to simulate lost connectivity. It implements only what the
/// tests use of NIP-01; it says nothing about real relays.
final class FakeRelay {
  final List<Map<String, dynamic>> stored = <Map<String, dynamic>>[];
  final List<_Conn> _conns = <_Conn>[];
  bool online = true;

  /// Opener for [RelayPool] / adapters.
  WebSocketChannel open(Uri uri) {
    if (!online) throw StateError('relay offline');
    final conn = _Conn(this);
    _conns.add(conn);
    return conn.channel;
  }

  /// Drops all sockets and refuses new ones.
  void goOffline() {
    online = false;
    for (final c in List<_Conn>.of(_conns)) {
      c.close();
    }
  }

  void goOnline() => online = true;

  static bool matches(Map<String, dynamic> filter, Map<String, dynamic> e) {
    final kinds = filter['kinds'];
    if (kinds is List && !kinds.contains(e['kind'])) return false;
    final authors = filter['authors'];
    if (authors is List && !authors.contains(e['pubkey'])) return false;
    final since = filter['since'];
    if (since is int && (e['created_at'] as int) < since) return false;
    for (final key in filter.keys.where((String k) => k.startsWith('#'))) {
      final wanted = (filter[key] as List).cast<String>();
      final name = key.substring(1);
      final has = (e['tags'] as List).any(
          (t) => t is List && t.length >= 2 && t[0] == name && wanted.contains(t[1]));
      if (!has) return false;
    }
    return true;
  }
}

final class _Conn {
  _Conn(this.relay) {
    final fromClient = StreamController<dynamic>();
    final toClient = StreamController<dynamic>();
    _out = toClient;
    channel = _FakeSocket(
      StreamChannel<dynamic>(toClient.stream, fromClient.sink),
      onClose: close,
    );
    fromClient.stream.listen(_onMessage, onDone: close);
  }

  final FakeRelay relay;
  late final WebSocketChannel channel;
  late final StreamController<dynamic> _out;
  final Map<String, List<Map<String, dynamic>>> _subs = <String, List<Map<String, dynamic>>>{};
  bool _closed = false;

  void _send(Object message) {
    if (!_closed) _out.add(jsonEncode(message));
  }

  void _onMessage(dynamic data) {
    final msg = jsonDecode(data as String) as List;
    switch (msg[0]) {
      case 'REQ':
        final id = msg[1] as String;
        final filters = <Map<String, dynamic>>[
          for (final f in msg.sublist(2)) Map<String, dynamic>.from(f as Map)
        ];
        _subs[id] = filters;
        for (final e in List<Map<String, dynamic>>.of(relay.stored)) {
          if (filters.any((f) => FakeRelay.matches(f, e))) _send(<Object>['EVENT', id, e]);
        }
        _send(<Object>['EOSE', id]);
      case 'CLOSE':
        _subs.remove(msg[1]);
      case 'EVENT':
        final e = Map<String, dynamic>.from(msg[1] as Map);
        if (!relay.stored.any((s) => s['id'] == e['id'])) {
          relay.stored.add(e);
          for (final c in List<_Conn>.of(relay._conns)) {
            if (c == this) continue;
            c._live(e);
          }
        }
     final id = e['id'];

if (id is String) {
  _send(<Object>['OK', id, true, '']);
}
    }
  }

  void _live(Map<String, dynamic> e) {
    _subs.forEach((String id, List<Map<String, dynamic>> filters) {
      if (filters.any((f) => FakeRelay.matches(f, e))) _send(<Object>['EVENT', id, e]);
    });
  }

  void close() {
    if (_closed) return;
    _closed = true;
    relay._conns.remove(this);
    _out.close();
  }
}

final class _FakeSocket extends StreamChannelMixin<dynamic> implements WebSocketChannel {
  _FakeSocket(this._channel, {required this.onClose});

  final StreamChannel<dynamic> _channel;
  final void Function() onClose;

  @override
  Stream<dynamic> get stream => _channel.stream;

  @override
  WebSocketSink get sink => _Sink(_channel.sink, onClose);

  @override
  Future<void> get ready => Future<void>.value();

  @override
  String? get protocol => null;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;
}

final class _Sink implements WebSocketSink {
  _Sink(this._sink, this._onClose);

  final StreamSink<dynamic> _sink;
  final void Function() _onClose;

  @override
  void add(dynamic data) => _sink.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) => _sink.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<dynamic> stream) => _sink.addStream(stream);

  @override
  Future<void> close([int? closeCode, String? closeReason]) {
    _onClose();
    return _sink.close();
  }

  @override
  Future<void> get done => _sink.done;
}

/// Wrapper without cryptography for protocol tests: the "wrap" carries the
/// rumor in clear text next to the recipient tag. It proves routing, offline
/// delivery and group logic only, never the encryption.
final class PlainWrapper implements GiftWrapper {
  int _n = 0;

  @override
  Future<Map<String, dynamic>> wrap(Rumor rumor, ChatIdentity me, String recipient) async {
    _n++;
    return <String, dynamic>{
      'id': 'w${_n.toString().padLeft(8, '0')}${rumor.id.substring(0, 20)}${recipient.substring(0, 20)}${me.publicKey.substring(0, 8)}',
      'pubkey': 'e' * 64,
      'created_at': rumor.createdAt - 86400,
      'kind': 1059,
      'tags': <List<String>>[
        <String>['p', recipient]
      ],
      'content': jsonEncode(<String, dynamic>{
        'id': rumor.id,
        'pubkey': rumor.pubkey,
        'created_at': rumor.createdAt,
        'kind': rumor.kind,
        'tags': rumor.tags,
        'content': rumor.content,
      }),
      'sig': '',
    };
  }

  @override
  Future<Rumor?> unwrap(Map<String, dynamic> wrapEvent, ChatIdentity me) async {
    final p = (wrapEvent['tags'] as List).firstWhere((t) => t[0] == 'p')[1];
    if (p != me.publicKey) return null;
    return Rumor.fromJson(Map<String, dynamic>.from(jsonDecode(wrapEvent['content'] as String) as Map));
  }
}
