import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_webrtc/flutter_webrtc.dart'
    show MediaStream, MediaStreamTrack, RTCDegradationPreference;
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:p2p_rooms/src/data/frame.dart';
import 'package:p2p_rooms/src/peer/peer_link.dart';
import 'package:p2p_rooms/src/security/signal_authenticator.dart';

import 'fake_media.dart';

/// In-memory stand-in for WebRTC used to test room protocol logic.
///
/// It proves nothing about real connectivity, media or SCTP behavior; those
/// are covered by the device tests in `example/integration_test`. It pairs
/// two [MemoryPeer]s through the same offer/answer exchange the room performs
/// and then relays control and data messages in order.
final class MemoryPeerNetwork {
  final Map<String, MemoryPeer> _initiators = <String, MemoryPeer>{};
  int _tokens = 0;

  /// Every link ever created.
  final List<MemoryPeer> peers = <MemoryPeer>[];

  /// Participants that vanished without saying goodbye.
  final Set<String> crashed = <String>{};

  /// Drop every unreliable message.
  bool dropUnreliable = false;

  /// Factory to hand to `Room.createAsHost` / `Room.joinAsGuest`.
  PeerChannelFactory get factory => create;

  /// Creates one link.
  Future<PeerChannel> create({
    required String remoteId,
    required bool isInitiator,
    required int generation,
    required IceConfig ice,
    required DataConfig data,
    required bool trickle,
    required bool receiveAudio,
    required bool receiveVideo,
    required Duration answerTimeout,
    required PeerLinkHandlers handlers,
  }) async {
    final peer = MemoryPeer._(this, remoteId, isInitiator, generation, handlers);
    peers.add(peer);
    return peer;
  }

  /// Links that are not closed.
  Iterable<MemoryPeer> get open => peers.where((MemoryPeer p) => !p.isClosed);

  /// Links between the two participants (either direction), not closed.
  Iterable<MemoryPeer> between(String a, String b) => open.where((MemoryPeer p) {
        final other = p._other;
        return other != null &&
            ((p.remoteId == a && other.remoteId == b) ||
                (p.remoteId == b && other.remoteId == a));
      });

  bool _blocked(MemoryPeer peer) =>
      crashed.contains(peer.remoteId) ||
      (peer._other != null && crashed.contains(peer._other!.remoteId));

  /// Cuts the network under [peer] and its counterpart (status disconnected).
  void cut(MemoryPeer peer) {
    final other = peer._other;
    peer._cut();
    other?._cut();
  }

  /// Restores the network; ICE-like recovery happens when the initiator
  /// restarts ICE, or immediately when [recoverNow] is true.
  void heal(MemoryPeer peer, {bool recoverNow = false}) {
    final other = peer._other;
    peer.severed = false;
    other?.severed = false;
    if (recoverNow) {
      peer._restore();
      other?._restore();
    }
  }

  /// Stops delivery on both sides without any status change, as a network
  /// that silently drops packets would; only heartbeats can notice.
  void silence(MemoryPeer peer) {
    peer.severed = true;
    peer._other?.severed = true;
  }

  /// Fails the link on both sides and keeps the network cut, so ICE restarts
  /// cannot help and only a rebuilt connection recovers.
  void breakLink(MemoryPeer peer) {
    final other = peer._other;
    peer.severed = true;
    other?.severed = true;
    peer._failNow();
    other?._failNow();
  }

  /// Marks the link failed on both sides (ICE/DTLS failure).
  void fail(MemoryPeer peer) {
    final other = peer._other;
    peer._failNow();
    other?._failNow();
  }

  /// Simulates [participantId] disappearing: nothing it sent is delivered and
  /// every link towards it fails.
  void crash(String participantId) {
    crashed.add(participantId);
    for (final peer in List<MemoryPeer>.of(open)) {
      final other = peer._other;
      final towardsCrashed = peer.remoteId == participantId;
      final ownedByCrashed = other != null && other.remoteId == participantId;
      if (towardsCrashed) {
        peer.severed = true;
        peer._failNow();
      } else if (ownedByCrashed) {
        peer.severed = true;
      }
    }
  }
}

/// One side of an in-memory link.
final class MemoryPeer implements PeerChannel {
  MemoryPeer._(this._net, this.remoteId, this.isInitiator, this.generation,
      this.handlers);

  final MemoryPeerNetwork _net;
  final PeerLinkHandlers handlers;
  MemoryPeer? _other;
  String? _token;
  LinkStatus _status = LinkStatus.connecting;
  bool _controlOpen = false;
  bool _closed = false;
  int _messageId = 1;
  int _reliableSequence = 0;
  int _unreliableSequence = 0;
  int _sent = 0;
  int _received = 0;

  /// Whether the network under this link is cut.
  bool severed = false;

  /// Number of ICE restarts requested on this side.
  int iceRestarts = 0;

  /// Tracks published on this link, by slot.
  final Map<String, ({MediaStreamTrack track, MediaStream stream})> localTracks =
      <String, ({MediaStreamTrack track, MediaStream stream})>{};

  /// Slots whose stream was already handed to the remote side.
  final Set<String> _delivered = <String>{};

  /// Offers sent on this link, including renegotiations.
  int offersSent = 0;

  /// Renegotiation requests received over the control channel.
  int renegotiationRequests = 0;

  @override
  final String remoteId;

  @override
  final bool isInitiator;

  @override
  final int generation;

  @override
  DateTime lastControlActivity = DateTime.now();

  @override
  LinkStatus get status => _status;

  @override
  bool get controlOpen => _controlOpen && !_closed;

  /// Whether [close] was called.
  bool get isClosed => _closed;

  @override
  Future<void> start() async {
    if (!isInitiator || _closed) return;
    final token = _token = 'mem${_net._tokens++}';
    _net._initiators[token] = this;
    await handlers.onSignal(
        SignalKind.offer, <String, dynamic>{'sdp': 'mem-offer:$token', 'g': generation});
  }

  @override
  Future<void> handleOffer(String sdp) async {
    if (_closed) return;
    final initiator = _net._initiators[sdp.split(':').last];
    if (initiator == null || initiator._closed) return;
    _other = initiator;
    initiator._other = this;
    await handlers.onSignal(
        SignalKind.answer, <String, dynamic>{'sdp': 'mem-answer', 'g': generation});
    _deliverMedia();
  }

  @override
  Future<void> handleAnswer(String sdp) async {
    final other = _other;
    if (_closed || other == null || other._closed || _net._blocked(this)) return;
    _restore();
    other._restore();
    _deliverMedia();
  }

  @override
  Future<void> handleCandidate(Map<String, dynamic> body) async {}

  @override
  Future<void> requestNegotiation() async {
    if (_closed) return;
    if (isInitiator) {
      await _renegotiate();
    } else if (controlOpen) {
      await sendControl(<String, dynamic>{'t': 'renego'});
    }
  }

  /// Sends a fresh offer, the way the real link does after tracks change.
  Future<void> _renegotiate() async {
    final token = _token;
    if (_closed || !isInitiator || token == null) return;
    offersSent++;
    await handlers.onSignal(SignalKind.offer,
        <String, dynamic>{'sdp': 'mem-offer:$token', 'g': generation});
  }

  /// Hands the remote side the streams it would receive through `onTrack`.
  ///
  /// WebRTC fires `onTrack` when a track is added, and stays silent when one
  /// is removed, which is exactly what this models: a receiver that wants to
  /// react to a removed track has to hear it over the control channel.
  void _deliverMedia() {
    final other = _other;
    if (_closed || other == null || other._closed) return;
    for (final entry in localTracks.entries) {
      if (_delivered.contains(entry.key)) continue;
      _delivered.add(entry.key);
      final source = entry.value.stream;
      final stream = source is FakeStream ? source.mirror() : source;
      scheduleMicrotask(() {
        if (_closed || other._closed) return;
        other.handlers.onRemoteStream(stream);
      });
    }
  }

  @override
  Future<void> restartIce() async {
    if (_closed || !isInitiator) return;
    iceRestarts++;
    final other = _other;
    if (other == null || severed || other.severed || _net._blocked(this)) return;
    _restore();
    other._restore();
  }

  @override
  Future<void> setLocalTrack(
      MediaStreamTrack track, MediaStream stream, int? maxBitrateKbps,
      {String? slot,
      RTCDegradationPreference? degradation,
      int? maxFramerate}) async {
    if (_closed) return;
    localTracks[slot ?? track.kind ?? 'video'] =
        (track: track, stream: stream);
  }

  @override
  Future<bool> clearLocalTrack(String slot) async {
    if (_closed) return false;
    final removed = localTracks.remove(slot) != null;
    _delivered.remove(slot);
    return removed;
  }

  @override
  ({String local, String remote})? get fingerprints {
    final other = _other;
    if (other == null) return null;
    return (local: 'sha-256 fp:${other.remoteId}', remote: 'sha-256 fp:$remoteId');
  }

  @override
  Future<void> sendControl(Map<String, dynamic> message) async {
    if (!controlOpen) {
      throw P2PException(
          P2PErrorCode.dataChannelClosed, 'Control channel is not open',
          peerId: remoteId);
    }
    final copy = jsonDecode(jsonEncode(message)) as Map<String, dynamic>;
    if (copy['t'] == 'renego') {
      // The real link answers this itself instead of passing it to the room.
      _deliver((MemoryPeer other) {
        other.lastControlActivity = DateTime.now();
        other.renegotiationRequests++;
        if (other.isInitiator) {
          unawaited(other._renegotiate());
        }
      });
      return;
    }
    _deliver((MemoryPeer other) {
      other.lastControlActivity = DateTime.now();
      other.handlers.onControl(copy);
    });
  }

  @override
  Future<bool> sendMessage({
    required DataKind kind,
    required String topic,
    required Uint8List payload,
    required DataReliability reliability,
  }) async {
    if (_closed || _status != LinkStatus.connected) {
      throw P2PException(
          P2PErrorCode.dataChannelClosed, 'Data channel is not open',
          peerId: remoteId);
    }
    if (reliability == DataReliability.unreliable && _net.dropUnreliable) {
      return false;
    }
    final frame = DataFrame(
      kind: kind,
      topic: topic,
      messageId: _messageId++,
      sequence: reliability == DataReliability.reliable
          ? _reliableSequence++
          : _unreliableSequence++,
      payload: Uint8List.fromList(payload),
    );
    _sent++;
    _deliver((MemoryPeer other) {
      other._received++;
      other.handlers.onData(frame, reliability);
    });
    return true;
  }

  @override
  Future<ConnectionStats> stats() async => ConnectionStats(
        participantId: remoteId,
        bytesSent: 0,
        bytesReceived: 0,
        messagesSent: _sent,
        messagesReceived: _received,
        unreliableDropped: 0,
        candidateType: 'host',
      );

  @override
  Future<void> close() async {
    _closed = true;
    _controlOpen = false;
    _status = LinkStatus.closed;
  }

  void _deliver(void Function(MemoryPeer other) action) {
    final other = _other;
    if (other == null) return;
    scheduleMicrotask(() {
      if (_closed || other._closed || severed || other.severed) return;
      action(other);
    });
  }

  void _restore() {
    if (_closed) return;
    severed = false;
    _status = LinkStatus.connected;
    _controlOpen = true;
    lastControlActivity = DateTime.now();
    scheduleMicrotask(() {
      if (_closed || _status != LinkStatus.connected) return;
      handlers.onStatus(LinkStatus.connected);
      handlers.onControlOpen();
    });
  }

  void _cut() {
    if (_closed) return;
    severed = true;
    _status = LinkStatus.disconnected;
    scheduleMicrotask(() {
      if (!_closed && _status == LinkStatus.disconnected) {
        handlers.onStatus(LinkStatus.disconnected);
      }
    });
  }

  void _failNow() {
    if (_closed) return;
    _status = LinkStatus.failed;
    scheduleMicrotask(() {
      if (!_closed && _status == LinkStatus.failed) {
        handlers.onStatus(LinkStatus.failed);
      }
    });
  }
}
