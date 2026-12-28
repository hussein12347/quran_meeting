import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import '../../core/quran_coordinate.dart' show QuranTypography;
import 'maglis_config.dart';
import 'maglis_relay.dart';
import 'maglis_signal.dart';

enum MaglisJoinResult { success, notFound, full, denied, error }

/// Introduces peers to each other over several relays at once.
///
/// The free public Nostr relays carry everything. Cloudflare allows a limited
/// number of requests a day, so it is only the reserve: one person per room
/// listens there in silence, which costs nothing, for somebody who cannot get
/// through to the public relays. Only the two of them ever speak there.
class MaglisRelayFleet implements MaglisSignaling {
  final MaglisIdentity _identity;
  String get roomCode => _identity.roomCode;
  String get localPeerId => _identity.id;
  @override
  void Function(MaglisSignal signal)? onSignal;
  @override
  void Function()? onConnected;

  late final List<MaglisRelay> publicRelays;
  late final MaglisRelay reserve;

  /// Peers last heard through the reserve only, and at which check that was.
  final Map<String, int> _onReserve = {};

  /// The latest signal of each kind that is waiting for a relay.
  final Map<String, (String type, String content, String? targetId)> _waiting =
      {};

  /// Recent messages, and whether a public relay delivered them.
  final LinkedHashMap<String, bool> _seen = LinkedHashMap();
  final DateTime _startedAt = DateTime.now();

  /// What was sent lately, to repeat it if our clock turns out to be wrong.
  final List<String> _sent = [];
  bool _isClockChecked = false;
  Completer<void>? _opened;
  Completer<MaglisJoinResult>? _answer;
  Timer? _checkTimer;
  int _checks = 0;

  /// The check at which the reserve last heard that we are here.
  int? _announcedAt;
  bool _disposed = false;

  MaglisRelayFleet({required String roomCode})
      : _identity =
            MaglisIdentity(QuranTypography.toWesternDigits(roomCode.trim())) {
    publicRelays = [
      for (final url in MaglisConfig.publicRelays)
        MaglisRelay(
          url: Uri.parse(url),
          tags: () => MaglisCrypto.activeBlindedTags(roomCode),
          onOpen: _onOpen,
          onEvent: _onEvent,
          onRefused: _onRefused,
        ),
    ];
    reserve = MaglisRelay(
      url: Uri.parse('${MaglisConfig.reserveRelay}/room/${this.roomCode}'),
      // Every room has a relay of its own there, so its tag never has to change.
      tags: () => const [_reserveTag],
      onOpen: _onOpen,
      onEvent: _onEvent,
      // Answered at the edge, without waking the room.
      ping: 'ping',
      pingInterval: const Duration(seconds: 50),
      maxPause: const Duration(minutes: 5),
    );
  }

  static const String _reserveTag = 'room';

  Iterable<MaglisRelay> get _openPublic => publicRelays.where((r) => r.isOpen);
  bool get isConnected => reserve.isOpen || _openPublic.isNotEmpty;

  @override
  bool get hasReserve => reserve.isOpen;

  @override
  void openReserve() {
    if (!_disposed && !reserve.isPausing) unawaited(reserve.open());
  }

  /// Completes as soon as one relay is open. The reserve joins in when none of
  /// the public ones is within 2.5 seconds. Relays repeat failed attempts, so a
  /// moment without internet does not end it.
  @override
  Future<bool> connect() async {
    _checkTimer ??=
        Timer.periodic(const Duration(seconds: 25), (_) => _checkOpen());
    for (final relay in publicRelays) {
      unawaited(relay.open());
    }
    final opened = _opened = Completer<void>();
    Future<bool> isOpenWithin(int ms) async {
      if (!isConnected) {
        await opened.future
            .timeout(Duration(milliseconds: ms), onTimeout: () {});
      }
      return isConnected;
    }

    if (await isOpenWithin(2500)) return true;
    openReserve();
    return isOpenWithin(4000);
  }

  /// Asks for a meeting with this code that has a free place. The connections
  /// stay open, ready for joining it. Where somebody has to let us in first,
  /// they see [name], and [onWaiting] is called; that has no time limit as long
  /// as they are there.
  Future<MaglisJoinResult> findRoom({
    String name = '',
    void Function()? onWaiting,
  }) async {
    Future<void> ask() => send('join_probe', data: {if (name.isNotEmpty) 'n': name});
    Timer? waiting;
    final answer = _answer = Completer<MaglisJoinResult>();
    void found(MaglisJoinResult result) {
      if (!answer.isCompleted) answer.complete(result);
    }

    final timers = <Timer>[];
    void after(int ms, void Function() action) =>
        timers.add(Timer(Duration(milliseconds: ms), action));

    onSignal = (signal) {
      switch (signal.type) {
        // An older app in the same room lets everyone in, but not the others.
        case 'join_ack' when waiting == null || signal.data['ok'] == 1:
          found(MaglisJoinResult.success);
        case 'join_wait':
          if (waiting == null) {
            onWaiting?.call();
            timers.add(Timer.periodic(
                const Duration(seconds: 12), (_) => unawaited(ask())));
          }
          waiting?.cancel();
          timers.add(waiting = Timer(const Duration(seconds: 40),
              () => found(MaglisJoinResult.notFound)));
        case 'join_reject':
          found(signal.data['why'] == 'host'
              ? MaglisJoinResult.denied
              : MaglisJoinResult.full);
        case 'beacon':
          // It exists; if it is full or guarded, that answer is on its way.
          after(700, () {
            if (waiting == null) found(MaglisJoinResult.success);
          });
      }
    };
    try {
      if (!await connect()) return MaglisJoinResult.error;
      unawaited(ask());
      // Again for relays that opened later. Only when nobody answers at all, the
      // host may be one who has nothing but the reserve.
      after(750, ask);
      after(3000, () {
        onConnected = ask;
        openReserve();
      });
      after(7000, () {
        if (waiting == null) found(MaglisJoinResult.notFound);
      });
      return await answer.future;
    } finally {
      for (final timer in timers) {
        timer.cancel();
      }
      onSignal = onConnected = null;
    }
  }

  void _checkOpen() {
    _checks++;
    for (final relay in publicRelays) {
      relay.check();
    }
    if (_checks % 3 == 0) _checkReserve();
  }

  /// Elsewhere the free pings of the WebSocket protocol do this.
  void _checkReserve() {
    if (kIsWeb) reserve.check();
  }

  @override
  void check() {
    for (final relay in publicRelays) {
      relay.isOpen ? relay.check() : unawaited(relay.open());
    }
    _checkReserve();
  }

  @override
  void networkChanged() {
    for (final relay in publicRelays) {
      relay.reopen();
    }
    if (reserve.isOpen || reserve.isPausing) reserve.reopen();
  }

  @override
  Future<void> send(
    String type, {
    String? targetId,
    Iterable<String>? members,
    Map<String, dynamic> data = const {},
  }) async {
    if (_disposed) return;
    MaglisSignal signalTo(String? id) => MaglisSignal(
        type: type, senderId: localPeerId, targetId: id, data: data);
    final Map<String, dynamic> message;
    if (targetId == null && members == null) {
      assert(_open.contains(type), 'nobody would believe an open $type');
      message = signalTo(null).toJson();
    } else {
      final boxes = <String, String>{};
      for (final id in [?targetId, ...?members]) {
        final box = await seal(signalTo(id));
        if (box != null) boxes[id] = base64Encode(box);
      }
      if (boxes.isEmpty) return;
      message = {_sealed: boxes};
    }
    final content = await MaglisCrypto.encrypt(jsonEncode(message), roomCode);
    if (!isConnected) {
      _waiting['$type $targetId'] = (type, content, targetId);
      return;
    }
    await _publish(type, content, targetId);
  }

  /// The only ones that need no seal. They come from people nobody knows yet, so
  /// they prove nothing, and must never do more than make us answer.
  static const Set<String> _open = {'beacon', 'join_probe'};

  /// Holds what is sealed, by the ID of who can open it.
  static const String _sealed = 'x';

  @override
  Future<Uint8List?> seal(MaglisSignal signal) =>
      _identity.seal(signal.targetId!, jsonEncode(signal.toJson()));

  @override
  Future<MaglisSignal?> unseal(String from, Uint8List box) async {
    final clear = await _identity.unseal(from, box);
    if (clear == null) return null;
    try {
      return MaglisSignal.fromJson(jsonDecode(clear) as Map<String, dynamic>,
          from: from, to: localPeerId);
    } catch (_) {
      return null;
    }
  }

  Future<void> _publish(String type, String content, String? targetId) async {
    if (reserve.isOpen && _needsReserve(type, targetId)) {
      if (type == 'beacon') _announcedAt = _checks;
      reserve.send(await _identity.signEvent(const [_reserveTag], content));
    }
    if (_openPublic.isEmpty) return;
    if (!_isClockChecked) _sent.add(content);
    if (_sent.length > 10) _sent.removeAt(0);
    await _publishPublicly(content);
  }

  Future<void> _publishPublicly(String content) async {
    final frame = await _identity.signEvent(
        MaglisCrypto.activeBlindedTags(roomCode), content);
    for (final relay in _openPublic) {
      relay.send(frame);
    }
  }

  Future<void> _onRefused(MaglisRelay relay, String reason) async {
    if (_isClockChecked || !MaglisClock.isBlamedIn(reason)) return;
    _isClockChecked = true;
    _isClockChecked = await MaglisClock.readFrom(relay.url);
    if (!_isClockChecked || _disposed) return;
    for (final relay in publicRelays) {
      relay.check(); // The tags to listen for depend on the time, too.
    }
    final missed = List.of(_sent);
    _sent.clear();
    for (final content in missed) {
      await _publishPublicly(content);
    }
  }

  bool _needsReserve(String type, String? targetId) {
    if (type == 'join_probe') return true;
    final isAlone = _openPublic.isEmpty;
    if (targetId != null) return isAlone || _onReserve.containsKey(targetId);
    // Whoever is silent there for two minutes is linked by now, or gone.
    final isUsed = isAlone || _onReserve.values.any((c) => _checks - c <= 5);
    if (type != 'beacon') return isUsed;
    // Newcomers announce themselves, so once is enough, and every 5 minutes for
    // rooms that fell apart.
    final last = _announcedAt;
    return last == null || isUsed && _checks - last >= 12;
  }

  void _onOpen(MaglisRelay relay) {
    if (_opened?.isCompleted == false) _opened!.complete();
    if (relay == reserve) {
      _announcedAt = null;
    } else if (reserve.isPausing) {
      reserve.close(); // It was our own internet that was gone.
    }
    unawaited(_sendWaiting());
    onConnected?.call();
  }

  Future<void> _sendWaiting() async {
    final waiting = List.of(_waiting.values);
    _waiting.clear();
    for (final (type, content, targetId) in waiting) {
      await _publish(type, content, targetId);
    }
  }

  Future<void> _onEvent(MaglisRelay relay, Map<String, dynamic> event) async {
    final content = event['content'], createdAt = event['created_at'];
    final sender = event['pubkey'];
    if (_disposed || content is! String || sender is! String) return;
    if (sender == localPeerId) return;
    // Somebody else's copy of a message must not pass for the message itself.
    final key = '$sender $content';
    final isPublic = relay != reserve, wasPublic = _seen[key];
    // Left over from an earlier meeting. The reserve keeps nothing, and accepts
    // any clock.
    if (isPublic &&
        createdAt is int &&
        createdAt < MaglisClock.secondsAt(_startedAt) - 900) {
      return;
    }
    if (wasPublic != null && (wasPublic || !isPublic)) return;
    _seen[key] = isPublic;
    if (_seen.length > 200) _seen.remove(_seen.keys.first);

    final clear = await MaglisCrypto.decrypt(content, roomCode);
    if (clear == null || _disposed) return;
    final MaglisSignal? signal;
    try {
      signal = await _read(sender, jsonDecode(clear) as Map<String, dynamic>);
    } catch (_) {
      return;
    }
    if (signal == null || _disposed) return;
    isPublic ? _onReserve.remove(sender) : _onReserve[sender] = _checks;
    if (wasPublic == null) onSignal?.call(signal);
  }

  /// Null for what is not for us, or not from [sender].
  Future<MaglisSignal?> _read(
      String sender, Map<String, dynamic> message) async {
    if (message[_sealed] case final Map<String, dynamic> boxes) {
      final box = boxes[localPeerId];
      return box is String ? unseal(sender, base64Decode(box)) : null;
    }
    final signal = MaglisSignal.fromJson(message, from: sender);
    return _open.contains(signal.type) ? signal : null;
  }

  @override
  void dispose() {
    _disposed = true;
    if (_opened?.isCompleted == false) _opened!.complete();
    if (_answer?.isCompleted == false) {
      _answer!.complete(MaglisJoinResult.error);
    }
    _checkTimer?.cancel();
    for (final relay in [...publicRelays, reserve]) {
      relay.close();
    }
    _waiting.clear();
  }
}
