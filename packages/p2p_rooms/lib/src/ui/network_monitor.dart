import 'dart:async';

import 'network_snapshot_stub.dart'
    if (dart.library.io) 'network_snapshot_io.dart';

/// What happened to the device's network.
enum NetworkChange {
  /// The set of addresses changed (Wi-Fi to mobile data, another access
  /// point, a VPN, ...): existing connections are likely dead.
  switched,

  /// No usable address is left.
  lost,

  /// Addresses are back after a period without any.
  restored,
}

/// Watches the device's network addresses and reports changes.
///
/// Polls the interface list, which needs no plugin and catches every switch
/// that matters for WebRTC: a new local address means new ICE candidates
/// and usually a dead old path. Not available in browsers, where the
/// stream stays silent.
class NetworkMonitor {
  NetworkMonitor({this.interval = const Duration(milliseconds: 1500)});

  final Duration interval;

  final StreamController<NetworkChange> _changes =
      StreamController<NetworkChange>.broadcast();
  Timer? _timer;
  String? _last;
  bool _checking = false;

  /// Network changes, in the order they were observed.
  Stream<NetworkChange> get changes => _changes.stream;

  /// Whether the last check found no usable address.
  bool get isOffline => _last != null && _last!.isEmpty;

  /// Starts polling. The first snapshot is the baseline, not a change.
  void start() {
    if (_timer != null || !networkSnapshotSupported) return;
    unawaited(checkNow());
    _timer = Timer.periodic(interval, (_) => unawaited(checkNow()));
  }

  /// Takes a snapshot right away, e.g. when the app returns to the
  /// foreground after the network may have changed.
  Future<void> checkNow() async {
    if (_checking || _changes.isClosed) return;
    _checking = true;
    try {
      final current = await networkSnapshot();
      if (current == null || _changes.isClosed) return;
      final previous = _last;
      _last = current;
      if (previous == null || previous == current) return;
      if (current.isEmpty) {
        _changes.add(NetworkChange.lost);
      } else if (previous.isEmpty) {
        _changes.add(NetworkChange.restored);
      } else {
        _changes.add(NetworkChange.switched);
      }
    } finally {
      _checking = false;
    }
  }

  Future<void> dispose() async {
    _timer?.cancel();
    _timer = null;
    await _changes.close();
  }
}
