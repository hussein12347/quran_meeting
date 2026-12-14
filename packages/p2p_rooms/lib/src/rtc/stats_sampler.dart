import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Typed snapshot of `RTCPeerConnection.getStats()` for one remote peer.
final class PeerStatsSnapshot {
  /// Creates a [PeerStatsSnapshot].
  const PeerStatsSnapshot({
    required this.participantId,
    required this.timestampMs,
    this.roundTripTimeMs,
    this.packetsReceived = 0,
    this.packetsLost = 0,
    this.selectedCandidateType,
    this.qualityLimitationReason,
  });

  /// Remote participant ID.
  final String participantId;

  /// Sample timestamp in epoch milliseconds.
  final int timestampMs;

  /// Current RTT in milliseconds, if reported.
  final double? roundTripTimeMs;

  /// Inbound RTP packets received.
  final int packetsReceived;

  /// Inbound RTP packets lost.
  final int packetsLost;

  /// Active ICE candidate type (`host`, `srflx`, `prflx`, `relay`), if known.
  final String? selectedCandidateType;

  /// Outbound RTP `qualityLimitationReason` (`none`, `bandwidth`, `cpu`, `other`).
  final String? qualityLimitationReason;

  /// Packet loss ratio in `[0.0, 1.0]`.
  double get packetLossRatio {
    final total = packetsReceived + packetsLost;
    if (total <= 0) return 0.0;
    return packetsLost / total;
  }

  /// Whether this peer's active ICE candidate path is relayed via TURN.
  bool get isRelayed => selectedCandidateType == 'relay';

  /// Maps raw `flutter_webrtc` [StatsReport] entries into a [PeerStatsSnapshot].
  static PeerStatsSnapshot fromReports({
    required String participantId,
    required List<StatsReport> reports,
    int? timestampMs,
  }) {
    final byId = <String, StatsReport>{
      for (final r in reports) r.id: r,
    };

    double? rttMs;
    var packetsReceived = 0;
    var packetsLost = 0;
    String? candidateType;
    String? limitationReason;

    for (final report in reports) {
      final values = report.values;
      if (report.type == 'candidate-pair' &&
          (values['nominated'] == true || values['selected'] == true) &&
          values['state'] == 'succeeded') {
        final rttSec = values['currentRoundTripTime'];
        if (rttSec is num) {
          rttMs = rttSec.toDouble() * 1000.0;
        }
        final local = byId[values['localCandidateId']];
        candidateType = local?.values['candidateType']?.toString();
      } else if (report.type == 'inbound-rtp') {
        final recv = values['packetsReceived'];
        final lost = values['packetsLost'];
        if (recv is num) packetsReceived += recv.toInt();
        if (lost is num && lost > 0) packetsLost += lost.toInt();
      } else if (report.type == 'outbound-rtp') {
        final reason = values['qualityLimitationReason']?.toString();
        if (reason != null && reason.isNotEmpty) {
          limitationReason = reason;
        }
      }
    }

    return PeerStatsSnapshot(
      participantId: participantId,
      timestampMs: timestampMs ?? DateTime.now().millisecondsSinceEpoch,
      roundTripTimeMs: rttMs,
      packetsReceived: packetsReceived,
      packetsLost: packetsLost,
      selectedCandidateType: candidateType,
      qualityLimitationReason: limitationReason,
    );
  }
}

/// Evaluates Wi-Fi / call quality thresholds against [PeerStatsSnapshot].
abstract final class MeetingQualityGate {
  /// Criterion 7: packet loss must remain under 1% on Wi-Fi.
  static const double maxWifiPacketLossRatio = 0.01;

  /// Returns `true` if [snapshot] passes the packet-loss quality gate.
  static bool passesLossGate(PeerStatsSnapshot snapshot) =>
      snapshot.packetLossRatio < maxWifiPacketLossRatio;
}

/// Periodic `getStats()` poller emitting typed [PeerStatsSnapshot] lists.
final class StatsSampler {
  StatsSampler({
    this.interval = const Duration(seconds: 5),
    required Future<List<PeerStatsSnapshot>> Function() sampleAll,
  }) : _sampleAll = sampleAll;

  final Duration interval;
  final Future<List<PeerStatsSnapshot>> Function() _sampleAll;

  final StreamController<List<PeerStatsSnapshot>> _snapshots =
      StreamController<List<PeerStatsSnapshot>>.broadcast();
  Timer? _timer;
  bool _sampling = false;

  /// Stream of periodic [PeerStatsSnapshot] batches across active peers.
  Stream<List<PeerStatsSnapshot>> get snapshots => _snapshots.stream;

  /// Starts periodic polling.
  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => unawaited(sampleNow()));
  }

  /// Polls once immediately and emits to [snapshots].
  Future<List<PeerStatsSnapshot>> sampleNow() async {
    if (_sampling) return const <PeerStatsSnapshot>[];
    _sampling = true;
    try {
      final batch = await _sampleAll();
      if (!_snapshots.isClosed) {
        _snapshots.add(batch);
      }
      return batch;
    } finally {
      _sampling = false;
    }
  }

  /// Stops polling and closes the stream.
  Future<void> dispose() async {
    _timer?.cancel();
    _timer = null;
    await _snapshots.close();
  }
}
