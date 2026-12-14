import 'dart:async';
import 'dart:convert';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'initiator_policy.dart';
import 'rtc_config.dart';
import 'stats_sampler.dart';

/// Lifecycle state of a single peer link.
enum PeerLinkStatus {
  /// Peer connection created and negotiation in progress.
  connecting,

  /// ICE/DTLS connected and `meeting-control` data channel open.
  connected,

  /// ICE temporarily disconnected (waiting for self-healing or restart).
  disconnected,

  /// ICE failed; restart or rejoin required.
  failed,

  /// Closed and disposed.
  closed,
}

/// Versioned payload sent over the reliable ordered `meeting-control` channel.
final class ControlChannelMessage {
  const ControlChannelMessage({
    this.version = 1,
    required this.type,
    this.data = const <String, dynamic>{},
  });

  final int version;
  final String type;
  final Map<String, dynamic> data;

  String encode() => jsonEncode(<String, dynamic>{
        'v': version,
        'type': type,
        'data': data,
      });

  static ControlChannelMessage? tryDecode(String raw) {
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      final type = map['type'];
      if (type is! String || type.isEmpty) return null;
      final rawData = map['data'];
      return ControlChannelMessage(
        version: (map['v'] as num?)?.toInt() ?? 1,
        type: type,
        data: rawData is Map
            ? Map<String, dynamic>.from(rawData)
            : const <String, dynamic>{},
      );
    } catch (_) {
      return null;
    }
  }
}

/// Callbacks emitted by a [MeetingPeerLink] to [MeetingRoom].
final class MeetingPeerLinkCallbacks {
  const MeetingPeerLinkCallbacks({
    required this.onOffer,
    required this.onAnswer,
    required this.onIceCandidate,
    required this.onRenegotiateRequested,
    required this.onStatusChanged,
    required this.onRemoteStream,
    required this.onControlMessage,
    required this.onIceRestartExhausted,
  });

  final Future<void> Function(String sdp) onOffer;
  final Future<void> Function(String sdp) onAnswer;
  final Future<void> Function(String candidate, String? sdpMid, int? sdpMLineIndex)
      onIceCandidate;
  final Future<void> Function() onRenegotiateRequested;
  final void Function(PeerLinkStatus status) onStatusChanged;
  final void Function(MediaStream? stream) onRemoteStream;
  final void Function(ControlChannelMessage message) onControlMessage;
  final void Function() onIceRestartExhausted;
}

/// Abstract peer-link contract so [MeetingRoom] is testable with fakes.
abstract interface class MeetingPeerLink {
  String get remoteParticipantId;
  bool get isInitiator;
  PeerLinkStatus get status;

  /// Starts initial negotiation if [isInitiator].
  Future<void> start();

  /// Applies an incoming SDP offer (guarded by monotonic [seq]).
  Future<void> handleOffer(String sdp, {required int seq});

  /// Applies an incoming SDP answer (guarded by monotonic [seq]).
  Future<void> handleAnswer(String sdp, {required int seq});

  /// Applies or buffers an incoming trickle ICE candidate.
  Future<void> addIceCandidate({
    required String candidate,
    String? sdpMid,
    int? sdpMLineIndex,
  });

  /// Adds or replaces a local track (`addTrack` once per kind, `replaceTrack` on swaps).
  Future<void> setLocalTrack(MediaStreamTrack track, MediaStream stream);

  /// Updates `RTCRtpEncoding` send limits on the video sender without renegotiating.
  Future<void> setVideoSendLimits({
    int? maxBitrateKbps,
    int? maxFramerate,
    double? scaleResolutionDownBy,
  });

  /// Requests renegotiation (initiator creates offer; responder requests initiator).
  Future<void> requestNegotiation();

  /// Sends a versioned message over the `meeting-control` data channel.
  Future<void> sendControl(ControlChannelMessage message);

  /// Triggers an ICE restart on this peer link.
  Future<void> restartIce();

  /// Samples `RTCPeerConnection.getStats()` into a typed [PeerStatsSnapshot].
  Future<PeerStatsSnapshot?> sampleStats();

  /// Closes timers, data channel, peer connection, and owned resources in strict order.
  Future<void> close();
}

/// Factory creating [MeetingPeerLink] instances per remote peer.
abstract interface class MeetingPeerLinkFactory {
  Future<MeetingPeerLink> create({
    required String localParticipantId,
    required String remoteParticipantId,
    required RtcConfig rtcConfig,
    required MeetingPeerLinkCallbacks callbacks,
  });
}

/// Default WebRTC factory backed by `flutter_webrtc`.
final class WebRtcPeerLinkFactory implements MeetingPeerLinkFactory {
  const WebRtcPeerLinkFactory();

  @override
  Future<MeetingPeerLink> create({
    required String localParticipantId,
    required String remoteParticipantId,
    required RtcConfig rtcConfig,
    required MeetingPeerLinkCallbacks callbacks,
  }) async {
    final isInitiator = InitiatorPolicy.isInitiator(
      localParticipantId: localParticipantId,
      remoteParticipantId: remoteParticipantId,
    );
    final pcConfig = await rtcConfig.toPeerConnectionConfiguration();
    final pc = await createPeerConnection(pcConfig);
    final link = WebRtcPeerLink._(
      remoteParticipantId: remoteParticipantId,
      isInitiator: isInitiator,
      pc: pc,
      callbacks: callbacks,
    );
    await link._init();
    return link;
  }
}

/// Real `flutter_webrtc` implementation owning exactly one `RTCPeerConnection`.
final class WebRtcPeerLink implements MeetingPeerLink {
  WebRtcPeerLink._({
    required this.remoteParticipantId,
    required this.isInitiator,
    required RTCPeerConnection pc,
    required MeetingPeerLinkCallbacks callbacks,
  })  : _pc = pc,
        _callbacks = callbacks;

  @override
  final String remoteParticipantId;

  @override
  final bool isInitiator;

  final RTCPeerConnection _pc;
  final MeetingPeerLinkCallbacks _callbacks;

  RTCDataChannel? _controlChannel;
  final Map<String, RTCRtpSender> _sendersByKind = <String, RTCRtpSender>{};
  final List<RTCIceCandidate> _pendingCandidates = <RTCIceCandidate>[];
  Timer? _iceRestartTimer;

  PeerLinkStatus _status = PeerLinkStatus.connecting;
  bool _remoteDescriptionSet = false;
  bool _closed = false;
  int _lastAppliedSdpSeq = -1;
  int _iceRestartCount = 0;

  static const int _maxIceRestarts = 2;

  @override
  PeerLinkStatus get status => _status;

  Future<void> _init() async {
    _pc.onIceCandidate = (RTCIceCandidate c) {
      if (_closed || c.candidate == null || c.candidate!.isEmpty) return;
      unawaited(
        _callbacks.onIceCandidate(c.candidate!, c.sdpMid, c.sdpMLineIndex),
      );
    };
    _pc.onIceConnectionState = _onIceState;
    _pc.onConnectionState = _onPcState;
    _pc.onTrack = (RTCTrackEvent event) {
      if (_closed) return;
      if (event.streams.isNotEmpty) {
        _callbacks.onRemoteStream(event.streams.first);
      }
    };

    final init = RTCDataChannelInit()
      ..negotiated = true
      ..id = 0
      ..ordered = true;
    final channel = await _pc.createDataChannel('meeting-control', init);
    _controlChannel = channel;
    channel.onMessage = (RTCDataChannelMessage msg) {
      if (_closed || msg.isBinary) return;
      final parsed = ControlChannelMessage.tryDecode(msg.text);
      if (parsed != null) _callbacks.onControlMessage(parsed);
    };
  }

  void _onIceState(RTCIceConnectionState state) {
    if (_closed) return;
    if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
      if (_iceRestartCount < _maxIceRestarts) {
        _iceRestartCount++;
        _setStatus(PeerLinkStatus.disconnected);
        if (isInitiator) {
          unawaited(_performIceRestart());
        } else {
          unawaited(_callbacks.onRenegotiateRequested());
        }
      } else {
        _setStatus(PeerLinkStatus.failed);
        _callbacks.onIceRestartExhausted();
      }
    } else if (state == RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
      _setStatus(PeerLinkStatus.disconnected);
    } else if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
        state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
      _iceRestartCount = 0;
      _setStatus(PeerLinkStatus.connected);
    }
  }

  void _onPcState(RTCPeerConnectionState state) {
    if (_closed) return;
    if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
      _iceRestartCount = 0;
      _setStatus(PeerLinkStatus.connected);
    } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
      _setStatus(PeerLinkStatus.failed);
    }
  }

  Future<void> _performIceRestart() async {
    if (_closed || !isInitiator) return;
    await _pc.restartIce();
    final offer = await _pc.createOffer(<String, dynamic>{'iceRestart': true});
    await _pc.setLocalDescription(offer);
    if (offer.sdp != null) {
      await _callbacks.onOffer(offer.sdp!);
    }
  }

  void _setStatus(PeerLinkStatus next) {
    if (_status == next) return;
    _status = next;
    _callbacks.onStatusChanged(next);
  }

  @override
  Future<void> start() async {
    if (_closed || !isInitiator) return;
    final offer = await _pc.createOffer();
    await _pc.setLocalDescription(offer);
    if (offer.sdp != null) {
      await _callbacks.onOffer(offer.sdp!);
    }
  }

  @override
  Future<void> handleOffer(String sdp, {required int seq}) async {
    if (_closed || seq <= _lastAppliedSdpSeq) return;
    _lastAppliedSdpSeq = seq;
    final sanitizedSdp = _stripVideoCodec(sdp, 'H265');
    try {
      await _pc.setRemoteDescription(
        RTCSessionDescription(sanitizedSdp, 'offer'),
      );
      _remoteDescriptionSet = true;
      await _flushPendingCandidates();
      final answer = await _pc.createAnswer();
      await _pc.setLocalDescription(answer);
      if (answer.sdp != null) {
        await _callbacks.onAnswer(answer.sdp!);
      }
    } catch (e) {
      try {
        final state = await _pc.getSignalingState();
        if (state == RTCSignalingState.RTCSignalingStateHaveRemoteOffer) {
          await _pc.setLocalDescription(RTCSessionDescription('', 'rollback'));
        }
      } catch (_) {}
      if (_status != PeerLinkStatus.connected) {
        rethrow;
      }
    }
  }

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

  @override
  Future<void> handleAnswer(String sdp, {required int seq}) async {
    if (_closed || seq <= _lastAppliedSdpSeq) return;
    _lastAppliedSdpSeq = seq;
    await _pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
    _remoteDescriptionSet = true;
    await _flushPendingCandidates();
  }

  @override
  Future<void> addIceCandidate({
    required String candidate,
    String? sdpMid,
    int? sdpMLineIndex,
  }) async {
    if (_closed) return;
    final ice = RTCIceCandidate(candidate, sdpMid, sdpMLineIndex);
    if (!_remoteDescriptionSet) {
      _pendingCandidates.add(ice);
      return;
    }
    await _pc.addCandidate(ice);
  }

  Future<void> _flushPendingCandidates() async {
    final pending = List<RTCIceCandidate>.of(_pendingCandidates);
    _pendingCandidates.clear();
    for (final c in pending) {
      if (_closed) return;
      await _pc.addCandidate(c);
    }
  }

  @override
  Future<void> setLocalTrack(MediaStreamTrack track, MediaStream stream) async {
    if (_closed) return;
    final kind = track.kind ?? 'video';
    final existing = _sendersByKind[kind];
    if (existing != null) {
      await existing.replaceTrack(track);
    } else {
      RTCRtpTransceiver? reusable;
      try {
        final transceivers = await _pc.getTransceivers();
        for (final t in transceivers) {
          if (t.receiver.track?.kind == kind &&
              t.sender.track == null &&
              !_sendersByKind.values
                  .any((s) => s.senderId == t.sender.senderId)) {
            reusable = t;
            break;
          }
        }
      } catch (_) {}
      if (reusable != null) {
        await reusable.sender.replaceTrack(track);
        try {
          await reusable.setDirection(TransceiverDirection.SendRecv);
        } catch (_) {}
        _sendersByKind[kind] = reusable.sender;
      } else {
        _sendersByKind[kind] = await _pc.addTrack(track, stream);
      }
    }
  }

  @override
  Future<void> setVideoSendLimits({
    int? maxBitrateKbps,
    int? maxFramerate,
    double? scaleResolutionDownBy,
  }) async {
    if (_closed) return;
    final sender = _sendersByKind['video'];
    if (sender == null || !_remoteDescriptionSet) return;
    try {
      final params = sender.parameters;
      final encodings = params.encodings;
      if (encodings == null || encodings.isEmpty) return;
      for (final encoding in encodings) {
        if (maxBitrateKbps != null) encoding.maxBitrate = maxBitrateKbps * 1000;
        if (maxFramerate != null) encoding.maxFramerate = maxFramerate;
        if (scaleResolutionDownBy != null) {
          encoding.scaleResolutionDownBy = scaleResolutionDownBy;
        }
      }
      await sender.setParameters(params);
    } catch (_) {}
  }

  @override
  Future<void> requestNegotiation() async {
    if (_closed) return;
    if (isInitiator) {
      await start();
    } else {
      await _callbacks.onRenegotiateRequested();
    }
  }

  @override
  Future<void> sendControl(ControlChannelMessage message) async {
    final ch = _controlChannel;
    if (_closed || ch == null) return;
    await ch.send(RTCDataChannelMessage(message.encode()));
  }

  @override
  Future<void> restartIce() async {
    if (_closed) return;
    if (isInitiator) {
      await _performIceRestart();
    } else {
      await _callbacks.onRenegotiateRequested();
    }
  }

  @override
  Future<PeerStatsSnapshot?> sampleStats() async {
    if (_closed) return null;
    try {
      final reports = await _pc.getStats();
      return PeerStatsSnapshot.fromReports(
        participantId: remoteParticipantId,
        reports: reports,
      );
    } catch (_) {
      return null;
    }
  }

  /// Strict teardown order:
  /// 1. Stop timers
  /// 2. Close data channel
  /// 3. `pc.close()`
  /// 4. `pc.dispose()`
  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _status = PeerLinkStatus.closed;
    _iceRestartTimer?.cancel();
    _iceRestartTimer = null;
    _pendingCandidates.clear();

    _pc.onIceCandidate = null;
    _pc.onIceConnectionState = null;
    _pc.onConnectionState = null;
    _pc.onTrack = null;

    final ch = _controlChannel;
    _controlChannel = null;
    if (ch != null) {
      ch.onMessage = null;
      ch.onDataChannelState = null;
      try {
        await ch.close();
      } catch (_) {}
    }

    _sendersByKind.clear();
    try {
      await _pc.close();
    } catch (_) {}
    try {
      await _pc.dispose();
    } catch (_) {}
  }
}

