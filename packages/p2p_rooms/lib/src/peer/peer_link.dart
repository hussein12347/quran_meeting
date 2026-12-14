import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../config/data_config.dart';
import '../config/ice_config.dart';
import '../data/frame.dart';
import '../data/reassembler.dart';
import '../errors/p2p_exception.dart';
import '../models/data_types.dart';
import '../models/enums.dart';
import '../security/fingerprint.dart';
import '../security/signal_authenticator.dart';
import '../util/async_lock.dart';

/// Transport-level state of one peer connection.
enum LinkStatus {
  /// Negotiating or gathering candidates.
  connecting,

  /// Transport is up and the control channel is open.
  connected,

  /// Connectivity was lost but may come back.
  disconnected,

  /// ICE or DTLS failed.
  failed,

  /// The link was closed locally.
  closed,
}

/// Callbacks a [PeerLink] uses to talk to its owner.
final class PeerLinkHandlers {
  /// Creates handlers.
  const PeerLinkHandlers({
    required this.onSignal,
    required this.onStatus,
    required this.onControl,
    required this.onData,
    required this.onRemoteStream,
    required this.onControlOpen,
    required this.onError,
  });

  /// A description or candidate must be delivered to the remote peer.
  final Future<void> Function(SignalKind kind, Map<String, dynamic> body)
      onSignal;

  /// The transport status changed.
  final void Function(LinkStatus status) onStatus;

  /// A control message arrived.
  final void Function(Map<String, dynamic> message) onControl;

  /// A complete application message arrived.
  final void Function(DataFrame frame, DataReliability reliability) onData;

  /// A remote media stream became available.
  final void Function(MediaStream stream) onRemoteStream;

  /// The control channel opened.
  final void Function() onControlOpen;

  /// A non-fatal error occurred.
  final void Function(P2PException error) onError;
}

/// What a room needs from its connection to one participant.
///
/// [PeerLink] is the WebRTC implementation. The interface is the seam that
/// lets protocol tests run a room against an in-memory transport.
abstract interface class PeerChannel {
  /// Remote participant.
  String get remoteId;

  /// Whether this side creates offers.
  bool get isInitiator;

  /// Incremented whenever the connection is rebuilt.
  int get generation;

  /// Current status.
  LinkStatus get status;

  /// Whether the control channel is open.
  bool get controlOpen;

  /// Last time anything arrived on the control channel.
  DateTime get lastControlActivity;

  /// Starts the first negotiation (initiator only).
  Future<void> start();

  /// Applies a remote offer and answers it. [negotiation] is the offer's
  /// sequence number, echoed in the answer; older offers are ignored.
  Future<void> handleOffer(String sdp, {int? negotiation});

  /// Applies a remote answer (initiator only). An answer whose
  /// [negotiation] does not match the offer in flight is stale and ignored.
  Future<void> handleAnswer(String sdp, {int? negotiation});

  /// Adds a remote ICE candidate.
  Future<void> handleCandidate(Map<String, dynamic> body);

  /// Triggers renegotiation after local tracks changed.
  Future<void> requestNegotiation();

  /// Restarts ICE (initiator only).
  Future<void> restartIce();

  /// Publishes [track]; replaces the previous track in the same [slot]
  /// (default: the track kind, so camera and microphone use `video` and
  /// `audio`; a screen share uses its own slots).
  ///
  /// Returns true when a new sender was added, which needs a renegotiation;
  /// false when an existing sender only swapped its track.
  Future<bool> setLocalTrack(
      MediaStreamTrack track, MediaStream stream, int? maxBitrateKbps,
      {String? slot,
      RTCDegradationPreference? degradation,
      int? maxFramerate});

  /// Stops publishing the track in [slot]; true if a renegotiation is
  /// needed. Camera and microphone keep their sender (with no track) so that
  /// turning them back on needs no renegotiation at all.
  Future<bool> clearLocalTrack(String slot);

  /// Local and remote DTLS certificate fingerprints once both are known.
  ({String local, String remote})? get fingerprints;

  /// Sends a control message.
  Future<void> sendControl(Map<String, dynamic> message);

  /// Sends one application message; false if it was dropped.
  Future<bool> sendMessage({
    required DataKind kind,
    required String topic,
    required Uint8List payload,
    required DataReliability reliability,
  });

  /// Transport statistics.
  Future<ConnectionStats> stats();

  /// Releases the connection and its buffers.
  Future<void> close();
}

/// Creates the connection to one participant.
typedef PeerChannelFactory = Future<PeerChannel> Function({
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
});

/// One RTCPeerConnection to one remote participant.
///
/// The initiator creates every offer; the responder only answers and asks the
/// initiator to renegotiate over the control channel. This removes offer
/// collisions, so no rollback support is needed from the platform.
final class PeerLink implements PeerChannel {
  PeerLink._({
    required this.remoteId,
    required this.isInitiator,
    required this.generation,
    required this.ice,
    required this.data,
    required this.trickle,
    required this.receiveAudio,
    required this.receiveVideo,
    required this.answerTimeout,
    required this.handlers,
  }) : _reassembler = Reassembler(data);

  /// Remote participant.
  @override
  final String remoteId;

  /// Whether this side creates offers.
  @override
  final bool isInitiator;

  /// Incremented whenever the peer connection is rebuilt.
  @override
  final int generation;

  /// ICE configuration.
  final IceConfig ice;

  /// Data limits.
  final DataConfig data;

  /// Whether candidates are sent separately (trickle ICE).
  final bool trickle;

  /// Offer to receive audio.
  final bool receiveAudio;

  /// Offer to receive video.
  final bool receiveVideo;

  /// Maximum wait for an answer to a sent offer.
  final Duration answerTimeout;

  /// Owner callbacks.
  final PeerLinkHandlers handlers;

  static const Duration _renegotiationTimeout = Duration(seconds: 10);

  static const int _controlId = 0;
  static const int _reliableId = 1;
  static const int _unreliableId = 2;

  final Reassembler _reassembler;
  final AsyncLock _lock = AsyncLock();
  final List<RTCIceCandidate> _pendingCandidates = <RTCIceCandidate>[];
  final Map<String, RTCRtpSender> _senders = <String, RTCRtpSender>{};
  String? _localFingerprint;
  String? _remoteFingerprint;

  @override
  ({String local, String remote})? get fingerprints {
    final local = _localFingerprint;
    final remote = _remoteFingerprint;
    return local == null || remote == null
        ? null
        : (local: local, remote: remote);
  }

  late RTCPeerConnection _pc;
  late RTCDataChannel _control;
  late RTCDataChannel _reliable;
  late RTCDataChannel _unreliable;
  Completer<void>? _gathered;
  Completer<void>? _answered;
  Completer<void>? _drain;
  bool _remoteDescriptionSet = false;
  bool _controlOpen = false;
  bool _closed = false;
  bool _negotiating = false;
  bool _negotiateAgain = false;
  bool _renegotiationPending = false;
  bool _iceRestartPending = false;
  bool _everConnected = false;
  int _negotiationId = 0;
  int _lastRemoteOffer = -1;
  Set<String> _remoteUfrags = const <String>{};
  LinkStatus _status = LinkStatus.connecting;
  MediaStream? _remoteStream;
  MediaStream? _ownedRemoteStream;
  int _nextMessageId = 1;
  int _reliableSequence = 0;
  int _unreliableSequence = 0;

  /// Application messages sent.
  int messagesSent = 0;

  /// Application messages received.
  int messagesReceived = 0;

  /// Unreliable messages dropped because the channel was congested.
  int unreliableDropped = 0;

  /// Last time anything arrived on the control channel.
  @override
  DateTime lastControlActivity = DateTime.now();

  /// Current status.
  @override
  LinkStatus get status => _status;

  /// Whether the control channel is open.
  @override
  bool get controlOpen => _controlOpen && !_closed;

  /// Remote stream, once received.
  MediaStream? get remoteStream => _remoteStream;

  /// Creates and wires a peer connection with the three data channels.
  static Future<PeerLink> create({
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
    final link = PeerLink._(
      remoteId: remoteId,
      isInitiator: isInitiator,
      generation: generation,
      ice: ice,
      data: data,
      trickle: trickle,
      receiveAudio: receiveAudio,
      receiveVideo: receiveVideo,
      answerTimeout: answerTimeout,
      handlers: handlers,
    );
    await link._open();
    return link;
  }

  Future<void> _open() async {
    _pc = await createPeerConnection(ice.toRtcConfiguration());
    _pc.onIceCandidate = _onLocalCandidate;
    _pc.onConnectionState = (RTCPeerConnectionState _) => _evaluate();
    _pc.onIceConnectionState = (RTCIceConnectionState _) => _evaluate();
    _pc.onIceGatheringState = (RTCIceGatheringState state) {
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete) {
        final waiter = _gathered;
        if (waiter != null && !waiter.isCompleted) waiter.complete();
      }
    };
    _pc.onTrack = _onTrack;

    _control = await _createChannel('p2p.ctl', _controlId, ordered: true);
    _reliable = await _createChannel('p2p.rel', _reliableId, ordered: true);
    _unreliable = await _createChannel('p2p.unrel', _unreliableId,
        ordered: false, maxRetransmits: data.unreliableMaxRetransmits);

    _control.onDataChannelState = _onControlState;
    _control.onMessage = _onControlMessage;
    _reliable.onMessage =
        (RTCDataChannelMessage m) => _onDataMessage(m, DataReliability.reliable);
    _unreliable.onMessage = (RTCDataChannelMessage m) =>
        _onDataMessage(m, DataReliability.unreliable);
    for (final channel in <RTCDataChannel>[_reliable, _unreliable]) {
      channel.bufferedAmountLowThreshold = data.lowWaterMark;
      channel.onBufferedAmountLow = (int _) => _signalDrain();
      channel.onDataChannelState = (RTCDataChannelState _) => _signalDrain();
    }
    if (_control.state == RTCDataChannelState.RTCDataChannelOpen) {
      _onControlState(RTCDataChannelState.RTCDataChannelOpen);
    }
  }

  Future<RTCDataChannel> _createChannel(
    String label,
    int id, {
    required bool ordered,
    int maxRetransmits = -1,
  }) {
    final init = RTCDataChannelInit()
      ..negotiated = true
      ..id = id
      ..ordered = ordered
      ..maxRetransmits = maxRetransmits
      ..binaryType = 'binary';
    return _pc.createDataChannel(label, init);
  }

  /// Starts the first negotiation (initiator only).
  @override
  Future<void> start() {
    if (!isInitiator) return Future<void>.value();
    return negotiate();
  }

  /// Creates and sends an offer; concurrent requests are coalesced.
  Future<void> negotiate() async {
    if (_closed || !isInitiator) return;
    if (_negotiating) {
      _negotiateAgain = true;
      return;
    }
    _negotiating = true;
    var lostAnswers = 0;
    try {
      do {
        _negotiateAgain = false;
        try {
          await _sendOffer();
        } on _Superseded {
          // An ICE restart replaced the offer in flight; send the new one.
          _negotiateAgain = true;
        } on P2PException catch (error) {
          // A renegotiation of a working link whose answer got lost is
          // retried instead of tearing the connection down.
          if (error.code != P2PErrorCode.joinTimeout ||
              !_everConnected ||
              ++lostAnswers > 2) {
            rethrow;
          }
          _negotiateAgain = true;
        }
      } while (_negotiateAgain && !_closed);
    } catch (error) {
      _fail('Negotiation failed', error);
    } finally {
      _negotiating = false;
    }
  }

  Future<void> _sendOffer() async {
    final iceRestart = _iceRestartPending;
    _iceRestartPending = false;
    final constraints = <String, dynamic>{
      'mandatory': <String, dynamic>{
        'OfferToReceiveAudio': receiveAudio,
        'OfferToReceiveVideo': receiveVideo,
        if (iceRestart) 'IceRestart': true,
      },
      'optional': <dynamic>[],
      'offerToReceiveAudio': receiveAudio,
      'offerToReceiveVideo': receiveVideo,
      if (iceRestart) 'iceRestart': true,
    };
    final offer = await _pc.createOffer(constraints);
    await _pc.setLocalDescription(offer);
    _localFingerprint ??= fingerprintFromSdp(offer.sdp);
    final description = trickle ? offer : await _gatheredDescription();
    final previous = _answered;
    final answered = Completer<void>();
    _answered = answered;
    if (previous != null && !previous.isCompleted) {
      previous.completeError(const _Superseded());
      unawaited(previous.future.catchError((Object _) {}));
    }
    final negotiation = ++_negotiationId;
    await handlers.onSignal(SignalKind.offer, <String, dynamic>{
      'sdp': description.sdp,
      'g': generation,
      'n': negotiation,
    });
    if (_iceRestartPending) {
      // restartIce() was called while this offer was being created: do not
      // wait for its answer, send the restarting offer right away.
      throw const _Superseded();
    }
    // A working link answers within a round trip or two; waiting the whole
    // join timeout (which covers host approval) only delays the retry.
    final timeout = _everConnected && answerTimeout > _renegotiationTimeout
        ? _renegotiationTimeout
        : answerTimeout;
    await answered.future.timeout(timeout, onTimeout: () {
      throw const P2PException(
          P2PErrorCode.joinTimeout, 'No answer to the offer was received');
    });
  }

  /// Applies a remote offer and sends the answer (responder only).
  @override
  Future<void> handleOffer(String sdp, {int? negotiation}) =>
      _lock.run(() async {
        if (_closed) return;
        if (negotiation != null) {
          if (negotiation <= _lastRemoteOffer) return;
          _lastRemoteOffer = negotiation;
        }
        try {
          final sanitizedSdp = _stripVideoCodec(sdp, 'H265');
          await _pc.setRemoteDescription(
              RTCSessionDescription(sanitizedSdp, 'offer'));
          _remoteDescriptionSet = true;
          _remoteUfrags = _ufragsOf(sanitizedSdp);
          _remoteFingerprint ??= fingerprintFromSdp(sanitizedSdp);
          await _flushCandidates();
          final answer = await _pc.createAnswer(<String, dynamic>{});
          await _pc.setLocalDescription(answer);
          _localFingerprint ??= fingerprintFromSdp(answer.sdp);
          final description = trickle ? answer : await _gatheredDescription();
          await handlers.onSignal(SignalKind.answer, <String, dynamic>{
            'sdp': description.sdp,
            'g': generation,
            if (negotiation != null) 'n': negotiation,
          });
          if (_renegotiationPending && _controlOpen) {
            _renegotiationPending = false;
            await sendControl(<String, dynamic>{'t': 'renego'});
          }
        } catch (error) {
          try {
            final state = await _pc.getSignalingState();
            if (state == RTCSignalingState.RTCSignalingStateHaveRemoteOffer) {
              await _pc.setLocalDescription(
                  RTCSessionDescription('', 'rollback'));
            }
          } catch (_) {}
          if (_status == LinkStatus.connected) {
            handlers.onError(P2PException(
              error is P2PException ? error.code : P2PErrorCode.connectionFailed,
              'Could not answer offer: $error',
              cause: error,
              peerId: remoteId,
            ));
          } else {
            _fail('Could not answer offer: $error', error);
          }
        }
      });

  String _stripVideoCodec(String sdp, String codecName) {
    final lines = sdp.split('\r\n');
    final separator = lines.length > 1 ? '\r\n' : '\n';
    final rawLines = separator == '\r\n' ? lines : sdp.split('\n');
    final targetUpper = codecName.toUpperCase();
    final dropPts = <String>{};
    final aptByPt = <String, String>{};

    for (final line in rawLines) {
      final rtpmap = RegExp(r'^a=rtpmap:(\d+)\s+([^/\s]+)/').firstMatch(line);
      if (rtpmap != null && rtpmap.group(2)!.toUpperCase() == targetUpper) {
        dropPts.add(rtpmap.group(1)!);
      }
      final apt = RegExp(r'^a=fmtp:(\d+)\s+.*\bapt=(\d+)').firstMatch(line);
      if (apt != null) {
        aptByPt[apt.group(1)!] = apt.group(2)!;
      }
    }
    if (dropPts.isEmpty) return sdp;

    for (final entry in aptByPt.entries) {
      if (dropPts.contains(entry.value)) {
        dropPts.add(entry.key);
      }
    }

    final out = <String>[];
    for (final line in rawLines) {
      if (line.startsWith('m=video ')) {
        final parts = line.split(' ');
        if (parts.length > 3) {
          final header = parts.take(3);
          final pts = parts.skip(3).where((pt) => !dropPts.contains(pt));
          out.add(<String>[...header, ...pts].join(' '));
          continue;
        }
      }
      final attrPt =
          RegExp(r'^a=(?:rtpmap|fmtp|rtcp-fb):(\d+)\b').firstMatch(line);
      if (attrPt != null && dropPts.contains(attrPt.group(1))) {
        continue;
      }
      out.add(line);
    }
    return out.join(separator);
  }

  /// Applies a remote answer (initiator only).
  @override
  Future<void> handleAnswer(String sdp, {int? negotiation}) =>
      _lock.run(() async {
        if (_closed) return;
        final waiter = _answered;
        // Only the answer to the offer in flight may be applied: an answer to
        // a superseded offer (for example one sent before an ICE restart)
        // carries credentials the remote side no longer uses.
        if (waiter == null || waiter.isCompleted) return;
        if (negotiation != null && negotiation != _negotiationId) return;
        try {
          await _pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
          _remoteDescriptionSet = true;
          _remoteUfrags = _ufragsOf(sdp);
          _remoteFingerprint ??= fingerprintFromSdp(sdp);
          await _flushCandidates();
          if (!waiter.isCompleted) waiter.complete();
        } catch (error) {
          if (!waiter.isCompleted) waiter.completeError(error);
        }
      });

  /// Adds a remote ICE candidate, buffering it until a description exists.
  @override
  Future<void> handleCandidate(Map<String, dynamic> body) async {
    final candidate = body['c'];
    if (candidate is! String || candidate.isEmpty) return;
    final mid = body['m'];
    final index = body['i'];
    final value = RTCIceCandidate(
        candidate, mid is String ? mid : null, index is int ? index : null);
    if (!_remoteDescriptionSet || _belongsToOtherDescription(candidate)) {
      // Either no description yet, or a candidate of an ICE restart whose
      // description has not arrived yet (signaling does not keep order).
      if (_pendingCandidates.length >= 64) _pendingCandidates.removeAt(0);
      _pendingCandidates.add(value);
      return;
    }
    try {
      await _pc.addCandidate(value);
    } catch (error) {
      handlers.onError(P2PException(
          P2PErrorCode.connectionFailed, 'Rejected remote candidate',
          cause: error, peerId: remoteId));
    }
  }

  static final RegExp _candidateUfrag = RegExp(r'\bufrag (\S+)');
  static final RegExp _sdpUfrag = RegExp(r'a=ice-ufrag:(\S+)');

  static Set<String> _ufragsOf(String sdp) => <String>{
        for (final match in _sdpUfrag.allMatches(sdp)) match.group(1)!,
      };

  bool _belongsToOtherDescription(String candidate) {
    if (_remoteUfrags.isEmpty) return false;
    final ufrag = _candidateUfrag.firstMatch(candidate)?.group(1);
    return ufrag != null && !_remoteUfrags.contains(ufrag);
  }

  Future<void> _flushCandidates() async {
    final pending = <RTCIceCandidate>[];
    final keep = <RTCIceCandidate>[];
    for (final candidate in _pendingCandidates) {
      (_belongsToOtherDescription(candidate.candidate ?? '') ? keep : pending)
          .add(candidate);
    }
    _pendingCandidates
      ..clear()
      ..addAll(keep);
    for (final candidate in pending) {
      try {
        await _pc.addCandidate(candidate);
      } catch (error) {
        handlers.onError(P2PException(
            P2PErrorCode.connectionFailed, 'Rejected buffered candidate',
            cause: error, peerId: remoteId));
      }
    }
  }

  Future<RTCSessionDescription> _gatheredDescription() async {
    final waiter = Completer<void>();
    _gathered = waiter;
    final state = await _pc.getIceGatheringState();
    if (state != RTCIceGatheringState.RTCIceGatheringStateComplete) {
      await waiter.future.timeout(ice.gatheringTimeout, onTimeout: () {});
    }
    final description = await _pc.getLocalDescription();
    if (description == null) {
      throw const P2PException(
          P2PErrorCode.connectionFailed, 'Local description unavailable');
    }
    return description;
  }

  void _onLocalCandidate(RTCIceCandidate candidate) {
    if (!trickle || _closed) return;
    final text = candidate.candidate;
    if (text == null || text.isEmpty) return;
    unawaited(handlers
        .onSignal(SignalKind.candidate, <String, dynamic>{
          'c': text,
          'm': candidate.sdpMid,
          'i': candidate.sdpMLineIndex,
          'g': generation,
        })
        .catchError((Object error) => handlers.onError(P2PException(
            P2PErrorCode.signalingFailure, 'Could not send candidate',
            cause: error, peerId: remoteId))));
  }

  /// Triggers renegotiation after local tracks changed.
  @override
  Future<void> requestNegotiation() async {
    if (_closed) return;
    if (isInitiator) {
      await negotiate();
    } else if (_remoteDescriptionSet && _controlOpen) {
      await sendControl(<String, dynamic>{'t': 'renego'});
    } else {
      _renegotiationPending = true;
    }
  }

  /// Restarts ICE (initiator only).
  @override
  ///
  /// An offer still waiting for its answer is abandoned: after a network
  /// change that answer is usually lost, and waiting for it would delay the
  /// restart by the whole answer timeout.
  Future<void> restartIce() async {
    if (_closed || !isInitiator) return;
    _iceRestartPending = true;
    try {
      await _pc.restartIce();
    } catch (_) {
      // The IceRestart offer option below still forces new credentials.
    }
    if (_negotiating) {
      _negotiateAgain = true;
      final waiter = _answered;
      if (waiter != null && !waiter.isCompleted) {
        waiter.completeError(const _Superseded());
        unawaited(waiter.future.catchError((Object _) {}));
      }
      return;
    }
    await negotiate();
  }

  /// Publishes [track]; replaces the previous track in the same slot.
  @override
  Future<bool> setLocalTrack(
      MediaStreamTrack track, MediaStream stream, int? maxBitrateKbps,
      {String? slot,
      RTCDegradationPreference? degradation,
      int? maxFramerate}) async {
    final kind = track.kind ?? 'audio';
    final key = slot ?? kind;
    final existing = _senders[key];
    var added = false;
    if (existing != null) {
      await existing.replaceTrack(track);
    } else {
      _senders[key] = await _pc.addTrack(track, stream);
      added = true;
    }
    if (kind == 'video' &&
        (maxBitrateKbps != null || degradation != null || maxFramerate != null)) {
      await _tuneSender(_senders[key]!, maxBitrateKbps, degradation, maxFramerate);
    }
    return added;
  }

  /// Stops publishing the track in [slot].
  ///
  /// Camera and microphone senders stay attached with no track, so the
  /// remote side keeps its receiver and turning the device back on is a
  /// plain track swap: no renegotiation, no new media section, and nothing
  /// that a lost signaling message could break.
  @override
  Future<bool> clearLocalTrack(String slot) async {
    final sender = _senders[slot];
    if (sender == null) return false;
    if (slot == 'audio' || slot == 'video') {
      await sender.replaceTrack(null);
      return false;
    }
    _senders.remove(slot);
    await _pc.removeTrack(sender);
    return true;
  }

  Future<void> _tuneSender(RTCRtpSender sender, int? kbps,
      RTCDegradationPreference? degradation, int? maxFramerate) async {
    try {
      final parameters = sender.parameters;
      if (degradation != null) parameters.degradationPreference = degradation;
      final encodings = parameters.encodings;
      if (encodings != null) {
        for (final encoding in encodings) {
          if (kbps != null) encoding.maxBitrate = kbps * 1000;
          if (maxFramerate != null) encoding.maxFramerate = maxFramerate;
        }
      }
      await sender.setParameters(parameters);
    } catch (error) {
      handlers.onError(P2PException(
          P2PErrorCode.mediaFailure, 'Could not tune the video sender',
          cause: error, peerId: remoteId));
    }
  }

  void _onTrack(RTCTrackEvent event) {
    unawaited(_attachRemoteTrack(event).catchError((Object error) {
      handlers.onError(P2PException(
          P2PErrorCode.mediaFailure, 'Could not attach remote track',
          cause: error, peerId: remoteId));
    }));
  }

  Future<void> _attachRemoteTrack(RTCTrackEvent event) async {
    if (_closed) return;
    MediaStream stream;
    if (event.streams.isNotEmpty) {
      stream = event.streams.first;
    } else {
      final created =
          _remoteStream ?? await createLocalMediaStream('remote-$remoteId');
      if (_remoteStream == null) _ownedRemoteStream = created;
      stream = created;
      if (!stream.getTracks().any((t) => t.id == event.track.id)) {
        try {
          await stream.addTrack(event.track);
        } catch (_) {
          await stream.addTrack(event.track, addToNative: false);
        }
      }
    }
    _remoteStream = stream;
    handlers.onRemoteStream(stream);
  }

  void _onControlState(RTCDataChannelState state) {
    if (_closed) return;
    if (state == RTCDataChannelState.RTCDataChannelOpen) {
      if (_controlOpen) return;
      _controlOpen = true;
      lastControlActivity = DateTime.now();
      handlers.onControlOpen();
      if (_renegotiationPending && !isInitiator && _remoteDescriptionSet) {
        _renegotiationPending = false;
        unawaited(sendControl(<String, dynamic>{'t': 'renego'})
            .catchError((Object _) {}));
      }
    } else if (state == RTCDataChannelState.RTCDataChannelClosed ||
        state == RTCDataChannelState.RTCDataChannelClosing) {
      _controlOpen = false;
    }
    _evaluate();
  }

  void _onControlMessage(RTCDataChannelMessage message) {
    if (_closed) return;
    lastControlActivity = DateTime.now();
    final decoded = _decodeControl(message);
    if (decoded == null) {
      handlers.onError(P2PException(
          P2PErrorCode.protocolViolation, 'Malformed control message',
          peerId: remoteId));
      return;
    }
    if (decoded['t'] == 'renego') {
      if (isInitiator) unawaited(negotiate());
      return;
    }
    handlers.onControl(decoded);
  }

  Map<String, dynamic>? _decodeControl(RTCDataChannelMessage message) {
    try {
      final text = message.isBinary ? utf8.decode(message.binary) : message.text;
      if (text.length > 256 * 1024) return null;
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      return null;
    }
    return null;
  }

  void _onDataMessage(RTCDataChannelMessage message, DataReliability how) {
    if (_closed || !message.isBinary) return;
    try {
      final frame = FrameCodec.decode(message.binary);
      if (how == DataReliability.unreliable &&
          (frame.isChunk ||
              frame.payload.length > data.maxUnreliableMessageSize)) {
        throw const P2PException(P2PErrorCode.protocolViolation,
            'Oversized or chunked unreliable frame');
      }
      final complete = _reassembler.add(frame);
      if (complete == null) return;
      messagesReceived++;
      handlers.onData(complete, how);
    } on P2PException catch (error) {
      handlers.onError(P2PException(error.code, error.message, peerId: remoteId));
    }
  }

  /// Sends a JSON control message.
  @override
  Future<void> sendControl(Map<String, dynamic> message) async {
    if (!controlOpen) {
      throw P2PException(
          P2PErrorCode.dataChannelClosed, 'Control channel is not open',
          peerId: remoteId);
    }
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(message)));
    await _control.send(RTCDataChannelMessage.fromBinary(bytes));
  }

  /// Sends one application message; returns false if it was dropped.
  @override
  Future<bool> sendMessage({
    required DataKind kind,
    required String topic,
    required Uint8List payload,
    required DataReliability reliability,
  }) async {
    if (_closed) {
      throw P2PException(
          P2PErrorCode.dataChannelClosed, 'Link is closed', peerId: remoteId);
    }
    final channel =
        reliability == DataReliability.reliable ? _reliable : _unreliable;
    if (channel.state != RTCDataChannelState.RTCDataChannelOpen) {
      throw P2PException(
          P2PErrorCode.dataChannelClosed, 'Data channel is not open',
          peerId: remoteId);
    }
    if (reliability == DataReliability.unreliable) {
      final buffered = await _buffered(channel);
      if (buffered > data.unreliableDropThreshold) {
        unreliableDropped++;
        return false;
      }
      final frame = DataFrame(
        kind: kind,
        topic: topic,
        messageId: _nextMessageId++ & 0xFFFFFFFF,
        sequence: _unreliableSequence++ & 0xFFFFFFFF,
        payload: payload,
      );
      await channel.send(RTCDataChannelMessage.fromBinary(FrameCodec.encode(frame)));
      messagesSent++;
      return true;
    }
    final messageId = _nextMessageId++ & 0xFFFFFFFF;
    final sequence = _reliableSequence++ & 0xFFFFFFFF;
    for (final frame in FrameCodec.split(
      kind: kind,
      topic: topic,
      messageId: messageId,
      sequence: sequence,
      payload: payload,
      chunkSize: data.chunkSize,
    )) {
      await _waitForDrain(channel);
      await channel.send(RTCDataChannelMessage.fromBinary(FrameCodec.encode(frame)));
    }
    messagesSent++;
    return true;
  }

  Future<int> _buffered(RTCDataChannel channel) async {
    try {
      return await channel.getBufferedAmount();
    } catch (_) {
      return channel.bufferedAmount ?? 0;
    }
  }

  Future<void> _waitForDrain(RTCDataChannel channel) async {
    final deadline = DateTime.now().add(data.sendTimeout);
    while (await _buffered(channel) > data.highWaterMark) {
      if (_closed || channel.state != RTCDataChannelState.RTCDataChannelOpen) {
        throw P2PException(
            P2PErrorCode.dataChannelClosed, 'Channel closed while sending',
            peerId: remoteId);
      }
      if (DateTime.now().isAfter(deadline)) {
        throw P2PException(
            P2PErrorCode.backpressureTimeout, 'Data channel did not drain',
            peerId: remoteId);
      }
      final waiter = Completer<void>();
      _drain = waiter;
      await Future.any<void>(<Future<void>>[
        waiter.future,
        Future<void>.delayed(const Duration(milliseconds: 40)),
      ]);
    }
  }

  void _signalDrain() {
    final waiter = _drain;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
  }

  void _evaluate() {
    if (_closed) return;
    final connection = _pc.connectionState;
    final iceState = _pc.iceConnectionState;
    LinkStatus next;
    if (connection == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
        iceState == RTCIceConnectionState.RTCIceConnectionStateFailed) {
      next = LinkStatus.failed;
    } else if (connection ==
            RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
        iceState == RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
      next = LinkStatus.disconnected;
    } else {
      final transportUp =
          connection == RTCPeerConnectionState.RTCPeerConnectionStateConnected ||
              iceState == RTCIceConnectionState.RTCIceConnectionStateConnected ||
              iceState == RTCIceConnectionState.RTCIceConnectionStateCompleted;
      next = transportUp && _controlOpen
          ? LinkStatus.connected
          : LinkStatus.connecting;
    }
    if (next == LinkStatus.connected) _everConnected = true;
    if (next == _status) return;
    _status = next;
    handlers.onStatus(next);
  }

  void _fail(String message, Object error) {
    if (_closed) return;
    handlers.onError(P2PException(
        error is P2PException ? error.code : P2PErrorCode.connectionFailed,
        message,
        cause: error,
        peerId: remoteId));
    _status = LinkStatus.failed;
    handlers.onStatus(LinkStatus.failed);
  }

  /// Reads transport statistics.
  @override
  Future<ConnectionStats> stats() async {
    var bytesSent = 0;
    var bytesReceived = 0;
    Duration? rtt;
    double? bitrate;
    String? candidateType;
    var relay = false;
    int? lost;
    try {
      final reports = await _pc.getStats();
      final byId = <String, StatsReport>{
        for (final report in reports) report.id: report,
      };
      for (final report in reports) {
        final values = report.values;
        if (report.type == 'candidate-pair' &&
            (values['nominated'] == true || values['selected'] == true) &&
            values['state'] == 'succeeded') {
          bytesSent = _asInt(values['bytesSent']) ?? bytesSent;
          bytesReceived = _asInt(values['bytesReceived']) ?? bytesReceived;
          final seconds = _asDouble(values['currentRoundTripTime']);
          if (seconds != null) {
            rtt = Duration(microseconds: (seconds * 1e6).round());
          }
          bitrate = _asDouble(values['availableOutgoingBitrate']);
          final local = byId[values['localCandidateId']];
          final remote = byId[values['remoteCandidateId']];
          candidateType = local?.values['candidateType']?.toString();
          relay = candidateType == 'relay' ||
              remote?.values['candidateType']?.toString() == 'relay';
        } else if (report.type == 'inbound-rtp') {
          lost = (lost ?? 0) + (_asInt(values['packetsLost']) ?? 0);
        }
      }
    } catch (_) {
      candidateType = null;
    }
    return ConnectionStats(
      participantId: remoteId,
      bytesSent: bytesSent,
      bytesReceived: bytesReceived,
      messagesSent: messagesSent,
      messagesReceived: messagesReceived,
      unreliableDropped: unreliableDropped,
      roundTrip: rtt,
      availableOutgoingBitrate: bitrate,
      candidateType: candidateType,
      usesRelay: relay,
      packetsLost: lost,
    );
  }

  static int? _asInt(Object? value) => value is num ? value.toInt() : null;

  static double? _asDouble(Object? value) =>
      value is num ? value.toDouble() : null;

  /// Releases the peer connection, channels and buffers.
  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _status = LinkStatus.closed;
    _controlOpen = false;
    _reassembler.clear();
    _pendingCandidates.clear();
    _signalDrain();
    for (final waiter in <Completer<void>?>[_gathered, _answered]) {
      if (waiter != null && !waiter.isCompleted) {
        waiter.completeError(const P2PException(
            P2PErrorCode.disposed, 'Link closed during negotiation'));
        unawaited(waiter.future.catchError((Object _) {}));
      }
    }
    _pc.onIceCandidate = null;
    _pc.onConnectionState = null;
    _pc.onIceConnectionState = null;
    _pc.onIceGatheringState = null;
    _pc.onTrack = null;
    for (final channel in <RTCDataChannel>[_control, _reliable, _unreliable]) {
      channel.onMessage = null;
      channel.onDataChannelState = null;
      channel.onBufferedAmountLow = null;
    }
    _senders.clear();
    final ownedStream = _ownedRemoteStream;
    _ownedRemoteStream = null;
    _remoteStream = null;
    if (ownedStream != null) {
      try {
        await ownedStream.dispose();
      } catch (_) {}
    }
    try {
      await _pc.close();
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      await _pc.dispose();
    } catch (_) {}
  }
}

/// Completes the answer waiter of an offer replaced by a newer one.
final class _Superseded implements Exception {
  const _Superseded();
}
