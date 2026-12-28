import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../network/maglis_config.dart';
import '../network/maglis_relay.dart';
import '../network/maglis_signal.dart';

/// How friends reach each other outside of meetings, while their apps are open.
abstract interface class FriendLine {
  /// Calls [onOpen] whenever friends may have missed that we are here.
  void open();

  /// Lets what is on its way leave first.
  Future<void> close();

  /// Nobody is told whether it arrives.
  void send(Map<String, dynamic> message, Iterable<String> to);

  /// Reopens whatever has died without telling us.
  void check();
}

typedef FriendLineOpener = FriendLine Function({
  required String privateKey,
  required bool Function(String id) knows,
  required void Function(String from, Map<String, dynamic> message) onMessage,
  required void Function() onOpen,
});

/// Over the same free Nostr relays that introduce the people of a meeting.
///
/// Everybody listens at an address made from their ID, another one every 15
/// minutes. A letter to it is sealed twice: only a friend can have written it
/// (inside), and the relay learns neither from whom nor to whom it is (outside).
class RelayFriendLine implements FriendLine {
  /// Whether we want to hear from them at all.
  final bool Function(String id) knows;
  final void Function(String from, Map<String, dynamic> message) onMessage;
  final void Function() onOpen;

  final MaglisIdentity _identity;

  /// What the relays see as the author: another one each time the app opens.
  final MaglisIdentity _envelope = MaglisIdentity('envelope');

  List<MaglisRelay> _relays = const [];

  /// Relays our friends have heard us on since we came.
  final Set<MaglisRelay> _greeted = {};
  Timer? _greeting;
  StreamSubscription<Object?>? _network;

  /// The same letter comes from every relay.
  final LinkedHashSet<String> _seen = LinkedHashSet();
  Future<void> _sending = Future.value(), _reading = Future.value();
  bool _isClockChecked = false;
  bool _isClosed = false;

  RelayFriendLine({
    required String privateKey,
    required this.knows,
    required this.onMessage,
    required this.onOpen,
  }) : _identity = MaglisIdentity.saved('friends', privateKey);

  /// More addresses than this in one letter, and relays may refuse it.
  static const int _mostReceivers = 20;

  /// Much older or newer is no news. Clocks further apart than this do not meet
  /// anyway, as the addresses depend on the time.
  static const int _maxAge = 3600;

  @override
  Future<void> open() async {
    await MaglisConfig.load();
    if (_isClosed) return;
    _relays = [
      for (final url in MaglisConfig.publicRelays)
        MaglisRelay(
          url: Uri.parse(url),
          tags: () => MaglisCrypto.activeBlindedTags(_identity.id),
          onOpen: _onRelayOpen,
          onEvent: (_, event) =>
              _reading = _reading.then((_) => _read(event)).catchError((_) {}),
          onRefused: _onRefused,
        ),
    ];
    for (final relay in _relays) {
      unawaited(relay.open());
    }
    try {
      _network = Connectivity()
          .onConnectivityChanged
          .listen((_) => check(), onError: (_) {});
    } catch (_) {} // Not every platform reports this; checks find out, too.
  }

  /// They open one after another. Friends may share only the last one with us.
  void _onRelayOpen(MaglisRelay relay) {
    if (_relays.every((other) => other == relay || !other.isOpen)) {
      _greeted.clear(); // We were gone.
    }
    if (_greeted.contains(relay)) return;
    _greeting ??= Timer(const Duration(milliseconds: 700), _greet);
  }

  void _greet() {
    _greeting = null;
    _greeted.addAll(_relays.where((relay) => relay.isOpen));
    if (_greeted.isNotEmpty) onOpen();
  }

  @override
  void check() {
    for (final relay in _relays) {
      relay.isOpen ? relay.check() : unawaited(relay.open());
    }
  }

  @override
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    _greeting?.cancel();
    unawaited(_network?.cancel());
    await _sending;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    for (final relay in _relays) {
      relay.close();
    }
  }

  @override
  void send(Map<String, dynamic> message, Iterable<String> to) {
    if (_isClosed) return;
    final all = to.toList();
    // One after another, so that they also arrive in this order.
    for (var i = 0; i < all.length; i += _mostReceivers) {
      final some = all.skip(i).take(_mostReceivers).toList();
      _sending =
          _sending.then((_) => _send(message, some)).catchError((_) {});
    }
  }

  Future<void> _send(Map<String, dynamic> message, List<String> to) async {
    final clear = jsonEncode({...message, 's': MaglisClock.seconds});
    final letters = <String, String>{};
    for (final id in to) {
      final box = await _identity.seal(id, clear);
      if (box == null) continue;
      letters[MaglisCrypto.blindedTag(id)] = await MaglisCrypto.encrypt(
          jsonEncode({'f': _identity.id, 'x': base64Encode(box)}), id);
    }
    if (letters.isEmpty) return;
    final frame =
        await _envelope.signEvent(letters.keys.toList(), jsonEncode(letters));
    for (final relay in _relays) {
      if (relay.isOpen) relay.send(frame);
    }
  }

  Future<void> _read(Map<String, dynamic> event) async {
    final content = event['content'];
    if (_isClosed || content is! String || !_seen.add(content)) return;
    if (_seen.length > 200) _seen.remove(_seen.first);

    final letters = jsonDecode(content) as Map<String, dynamic>;
    final letter = MaglisCrypto.activeBlindedTags(_identity.id)
        .map((address) => letters[address])
        .whereType<String>()
        .firstOrNull;
    if (letter == null) return;
    final outside = await MaglisCrypto.decrypt(letter, _identity.id);
    if (outside == null) return;
    final {'f': String from, 'x': String box} =
        jsonDecode(outside) as Map<String, dynamic>;
    if (!knows(from)) return;
    final clear = await _identity.unseal(from, base64Decode(box));
    if (clear == null || _isClosed) return;
    final message = jsonDecode(clear) as Map<String, dynamic>;
    final age = MaglisClock.seconds - (message['s'] as int);
    if (age.abs() <= _maxAge) onMessage(from, message);
  }

  /// A phone set by hand: from now on we use the time of the relays.
  Future<void> _onRefused(MaglisRelay relay, String reason) async {
    if (_isClockChecked || !MaglisClock.isBlamedIn(reason)) return;
    _isClockChecked = true;
    _isClockChecked = await MaglisClock.readFrom(relay.url);
    if (!_isClockChecked || _isClosed) return;
    check(); // Our own address depends on the time, too.
    onOpen();
  }
}
