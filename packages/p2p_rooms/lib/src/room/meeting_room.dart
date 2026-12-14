import 'dart:async';

import '../media/audio_router.dart';
import '../media/local_media.dart';
import '../media/screen_share.dart';
import '../rtc/meeting_peer_link.dart';
import '../rtc/rtc_config.dart';
import '../rtc/stats_sampler.dart';
import '../signaling/signaling_client.dart';
import '../signaling/signaling_codec.dart';
import '../topology/meeting_transport.dart';
import 'meeting_event.dart';
import 'participant.dart';

/// Active IP transport type observed by connectivity monitoring.
enum NetworkTransportType {
  wifi,
  cellular,
  ethernet,
  none,
}

/// Wakelock seam (backed by `wakelock_plus` in the host app) keeping the screen
/// awake during an active meeting and releasing it on end.
abstract interface class CallWakelock {
  Future<void> acquire();
  Future<void> release();
}

/// Configuration object injected into [MeetingRoom].
final class MeetingConfig {
  /// Creates a [MeetingConfig].
  const MeetingConfig({
    required this.localParticipantId,
    this.displayName,
    this.rtc = const RtcConfig(),
    this.transport = const MeshMeetingTransport(maxParticipants: 4),
    required this.joinToken,
    this.handoverGraceDuration = const Duration(seconds: 5),
    this.statsInterval = const Duration(seconds: 5),
    this.wakelock,
    this.onDisposeRenderers,
  });

  final String localParticipantId;
  final String? displayName;
  final RtcConfig rtc;
  final MeetingTransport transport;
  final JoinTokenProvider joinToken;
  final Duration handoverGraceDuration;
  final Duration statsInterval;
  final CallWakelock? wakelock;

  /// Optional hook invoked at the final step of [MeetingRoom.leave] teardown
  /// after connections and tracks are disposed.
  final Future<void> Function()? onDisposeRenderers;
}

/// Production meeting state machine and coordinator.
///
/// Dependencies arrive strictly via the constructor (zero global singletons).
/// Owns no UI or `BuildContext`.
final class MeetingRoom {
  /// Creates a [MeetingRoom].
  MeetingRoom({
    required MeetingSignaling signaling,
    required MeetingPeerLinkFactory peers,
    required LocalMedia media,
    required MeetingConfig config,
    AudioRouter? audioRouter,
    MeetingScreenShare? screenShare,
  })  : _signaling = signaling,
        _peers = peers,
        _media = media,
        _config = config,
        _audioRouter = audioRouter,
        _screenShare = screenShare;

  final MeetingSignaling _signaling;
  final MeetingPeerLinkFactory _peers;
  final LocalMedia _media;
  final MeetingConfig _config;
  final AudioRouter? _audioRouter;
  final MeetingScreenShare? _screenShare;

  final StreamController<MeetingEvent> _events =
      StreamController<MeetingEvent>.broadcast();
  final Map<String, MeetingParticipant> _participants =
      <String, MeetingParticipant>{};
  final Map<String, MeetingPeerLink> _links = <String, MeetingPeerLink>{};
  final Map<String, int> _lastSeqBySender = <String, int>{};

  StreamSubscription<SignalingEnvelope>? _envSub;
  StreamSubscription<SignalingConnectionState>? _sigStateSub;
  StreamSubscription<List<MeetingParticipant>>? _sfuParticipantsSub;
  StreamSubscription<String>? _sfuErrorsSub;
  SfuSession? _sfuSession;
  Timer? _handoverGraceTimer;
  StatsSampler? _statsSampler;

  MeetingRoomState _state = MeetingRoomState.idle;
  String _roomCode = '';
  int _outgoingSeq = 0;
  bool _isCellular = false;
  NetworkTransportType _transportType = NetworkTransportType.wifi;

  /// Stream of typed [MeetingEvent]s for the UI.
  Stream<MeetingEvent> get events => _events.stream;

  /// Current room state.
  MeetingRoomState get state => _state;

  /// Current participant snapshot.
  List<MeetingParticipant> get participants =>
      List<MeetingParticipant>.unmodifiable(_participants.values);

  /// Active topology mode (`mesh` or `sfu`).
  MeetingTopologyMode get topologyMode => _config.transport.mode;

  /// Whether screen sharing is supported on this platform.
  bool get isScreenShareSupported => _screenShare?.isSupported ?? false;

  /// Human-readable reason when [isScreenShareSupported] is false.
  String? get screenShareUnsupportedReason =>
      _screenShare?.unsupportedReason ?? 'Screen sharing is not configured.';

  /// Whether local screen sharing is currently active.
  bool get isScreenSharing => _screenShare?.isSharing ?? false;

  /// Periodic `getStats()` sampler active during the call.
  StatsSampler? get statsSampler => _statsSampler;

  /// Joins [roomCode] using the injected [MeetingSignaling], [LocalMedia], and
  /// [MeetingPeerLinkFactory].
  Future<void> join({
    required String roomCode,
    bool audio = true,
    bool video = true,
  }) async {
    if (_state != MeetingRoomState.idle) {
      throw StateError('MeetingRoom.join called from state $_state');
    }
    _roomCode = SignalingCodec.normalizeRoomCode(roomCode);
    _transition(MeetingRoomState.joining, 'join requested');
    if (!_events.isClosed) {
      _events.add(MeetingTopologyChanged(_config.transport.mode));
    }

    _participants[_config.localParticipantId] = MeetingParticipant(
      id: _config.localParticipantId,
      displayName: _config.displayName,
      isSelf: true,
      linkStatus: PeerLinkStatus.connected,
      audioMuted: !audio,
      videoMuted: !video,
    );

    if (_config.wakelock != null) {
      await _config.wakelock!.acquire();
    }
    if (_audioRouter != null) {
      await _audioRouter.initialize();
    }
    await _media.start(audio: audio, video: video);

    if (_config.transport case final SfuMeetingTransport sfu) {
      await _joinSfu(sfu);
      return;
    }

    _statsSampler = StatsSampler(
      interval: _config.statsInterval,
      sampleAll: () async {
        final out = <PeerStatsSnapshot>[];
        for (final link in _links.values) {
          final snap = await link.sampleStats();
          if (snap != null) out.add(snap);
        }
        return out;
      },
    )..start();

    _envSub = _signaling.envelopes.listen(_onEnvelope);
    _sigStateSub = _signaling.connectionState.listen(_onSignalingState);

    try {
      await _signaling.connect(
        roomCode: _roomCode,
        localParticipantId: _config.localParticipantId,
        joinToken: _config.joinToken,
        displayName: _config.displayName,
      );
      if (_state == MeetingRoomState.joining) {
        _transition(MeetingRoomState.waiting, 'signaling connected');
      }
    } catch (e) {
      _transition(MeetingRoomState.failed, 'signaling connect failed: $e');
      rethrow;
    }
  }

  Future<void> _joinSfu(SfuMeetingTransport sfu) async {
    try {
      final token = await _config.joinToken(_roomCode);
      final session = sfu.createSession();
      _sfuSession = session;
      _sfuParticipantsSub = session.remoteParticipants.listen((remotes) {
        final self = _participants[_config.localParticipantId];
        _participants.clear();
        if (self != null) {
          _participants[_config.localParticipantId] = self;
        }
        for (final p in remotes) {
          if (_participants.length >= sfu.maxParticipants) {
            _emitError(
              'Room exceeds ${sfu.maxParticipants} participant cap in sfu mode',
            );
            break;
          }
          if (p.id != _config.localParticipantId) {
            _participants[p.id] = p;
          }
        }
        _emitParticipants();
        if (_participants.length > 1) {
          _transition(MeetingRoomState.connected, 'sfu peers active');
        } else if (_state != MeetingRoomState.joining) {
          _transition(MeetingRoomState.waiting, 'alone in sfu room');
        }
      });
      _sfuErrorsSub = session.errors.listen(_emitError);
      await session.connect(
        roomCode: _roomCode,
        localParticipantId: _config.localParticipantId,
        token: token,
        displayName: _config.displayName,
      );
      final audioTrack = _media.audioTrack;
      if (audioTrack != null) {
        await session.publishTrack(audioTrack, kind: 'audio');
      }
      final videoTrack = _media.videoTrack;
      if (videoTrack != null) {
        await session.publishTrack(videoTrack, kind: 'video');
      }
      if (_state == MeetingRoomState.joining) {
        _transition(MeetingRoomState.waiting, 'sfu connected');
      }
    } catch (e) {
      _transition(MeetingRoomState.failed, 'sfu connect failed: $e');
      rethrow;
    }
  }

  void _transition(MeetingRoomState next, String reason) {
    if (_state == next) return;
    final prev = _state;
    _state = next;
    if (!_events.isClosed) {
      _events.add(
        MeetingStateChanged(previous: prev, current: next, reason: reason),
      );
    }
  }

  void _onSignalingState(SignalingConnectionState sigState) {
    if (_state == MeetingRoomState.ended || _state == MeetingRoomState.failed) {
      return;
    }
    if (sigState == SignalingConnectionState.unreachable) {
      if (_hasFlowingMedia()) {
        _transition(MeetingRoomState.degraded, 'signaling unreachable');
      } else {
        _transition(MeetingRoomState.failed, 'signaling unreachable');
      }
      return;
    }
    if (sigState == SignalingConnectionState.reconnecting ||
        sigState == SignalingConnectionState.disconnected) {
      if (_hasFlowingMedia()) {
        _transition(MeetingRoomState.degraded, 'signaling offline');
      }
      return;
    }
    if (sigState == SignalingConnectionState.connected) {
      _recomputeRoomState('signaling recovered');
    }
  }

  bool _hasFlowingMedia() => _links.values.any(
        (link) =>
            link.status == PeerLinkStatus.connected ||
            link.status == PeerLinkStatus.disconnected,
      );

  void _onEnvelope(SignalingEnvelope env) {
    if (_state == MeetingRoomState.ended || _state == MeetingRoomState.failed) {
      return;
    }
    if (env.from == _config.localParticipantId) return;

    // Monotonic per-sender seq deduplication & out-of-order drop.
    final lastSeq = _lastSeqBySender[env.from] ?? -1;
    if (env.seq <= lastSeq) return;
    _lastSeqBySender[env.from] = env.seq;

    switch (env) {
      case RosterEnvelope():
        unawaited(_reconcileRoster(env.participants));
      case JoinEnvelope():
        unawaited(_onPeerJoined(env.from, env.displayName));
      case OfferEnvelope():
        unawaited(_onOffer(env));
      case AnswerEnvelope():
        unawaited(_links[env.from]?.handleAnswer(env.sdp, seq: env.seq));
      case IceEnvelope():
        unawaited(
          _links[env.from]?.addIceCandidate(
            candidate: env.candidate,
            sdpMid: env.sdpMid,
            sdpMLineIndex: env.sdpMLineIndex,
          ),
        );
      case RenegotiateEnvelope():
        final link = _links[env.from];
        if (link != null && link.isInitiator) {
          unawaited(link.start());
        }
      case LeaveEnvelope():
        unawaited(_removePeer(env.from));
      case PresenceEnvelope():
      case HelloEnvelope():
      case PingEnvelope():
      case PongEnvelope():
      case ErrorEnvelope():
        break;
    }
  }

  Future<void> _reconcileRoster(List<String> rosterIds) async {
    final maxAllowed = _config.transport.maxParticipants;
    if (rosterIds.length > maxAllowed) {
      _emitError(
        'Room exceeds $maxAllowed participant cap in '
        '${_config.transport.mode.name} mode',
      );
      await leave(reason: 'participant cap exceeded', toFailed: true);
      return;
    }

    for (final peerId in rosterIds) {
      if (peerId == _config.localParticipantId) continue;
      if (!_links.containsKey(peerId)) {
        await _ensurePeerLink(peerId);
      }
    }
  }

  Future<void> _onPeerJoined(String peerId, String? displayName) async {
    final nextTotal = _participants.containsKey(peerId)
        ? _participants.length
        : _participants.length + 1;
    if (nextTotal > _config.transport.maxParticipants) {
      _emitError(
        'Cannot admit $peerId: max ${_config.transport.maxParticipants} '
        'participants in ${_config.transport.mode.name} mode',
      );
      return;
    }
    await _ensurePeerLink(peerId, displayName: displayName);
  }

  Future<void> _onOffer(OfferEnvelope env) async {
    if (!_links.containsKey(env.from) &&
        !_participants.containsKey(env.from) &&
        _participants.length >= _config.transport.maxParticipants) {
      _emitError(
        'Cannot admit ${env.from}: max ${_config.transport.maxParticipants} '
        'participants in ${_config.transport.mode.name} mode',
      );
      return;
    }
    final link = await _ensurePeerLink(env.from);
    if (link == null) return;
    await link.handleOffer(env.sdp, seq: env.seq);
  }

  /// Updates whether the active network transport is cellular and adapts capture.
  Future<void> setCellular(bool isCellular) async {
    if (_isCellular == isCellular) return;
    _isCellular = isCellular;
    await _adaptMediaForTopology();
  }

  /// Handles Wi-Fi <-> cellular network transport changes.
  ///
  /// Gives ICE [MeetingConfig.handoverGraceDuration] (default 5s) to recover
  /// automatically before triggering `restartIce()` on disconnected peers.
  Future<void> onTransportChanged(NetworkTransportType next) async {
    if (_transportType == next ||
        _state == MeetingRoomState.ended ||
        _state == MeetingRoomState.failed) {
      return;
    }
    _transportType = next;
    await setCellular(next == NetworkTransportType.cellular);
    if (next == NetworkTransportType.none) return;

    _handoverGraceTimer?.cancel();
    _handoverGraceTimer = Timer(_config.handoverGraceDuration, () {
      if (_state == MeetingRoomState.ended || _state == MeetingRoomState.failed) {
        return;
      }
      for (final link in _links.values) {
        if (link.status == PeerLinkStatus.disconnected ||
            link.status == PeerLinkStatus.failed) {
          unawaited(link.restartIce());
        }
      }
    });
  }

  /// App lifecycle hook: backgrounding mutes/stops camera capture cleanly.
  Future<void> onAppLifecycleChanged({required bool isBackground}) async {
    if (_state == MeetingRoomState.ended || _state == MeetingRoomState.failed) {
      return;
    }
    if (isBackground) {
      await setVideoMuted(true);
    }
  }

  /// Toggles local microphone mute at track level and notifies peers over `meeting-control`.
  Future<void> setAudioMuted(bool muted) async {
    await _media.setAudioMuted(muted);
    final self = _participants[_config.localParticipantId];
    if (self != null) {
      _participants[_config.localParticipantId] = self.copyWith(audioMuted: muted);
      _emitParticipants();
    }
    await _sfuSession?.setMuted(kind: 'video', muted: muted);
    await _sfuSession?.setMuted(kind: 'audio', muted: muted);
    await _broadcastMuteState();
  }

  /// Toggles local camera mute at track level and notifies peers over `meeting-control`.
  Future<void> setVideoMuted(bool muted) async {
    await _media.setVideoMuted(muted);
    final self = _participants[_config.localParticipantId];
    if (self != null) {
      _participants[_config.localParticipantId] = self.copyWith(videoMuted: muted);
      _emitParticipants();
    }
    await _sfuSession?.setMuted(kind: 'video', muted: muted);
    await _broadcastMuteState();
  }

  /// Switches front/rear camera without renegotiating.
  Future<void> switchCamera() => _media.switchCamera();

  /// Starts screen sharing (Android MediaProjection + FGS; disabled on iOS).
  Future<void> startScreenShare() async {
    final share = _screenShare;
    if (share == null || !share.isSupported) {
      _emitError(screenShareUnsupportedReason ?? 'Screen sharing unsupported');
      return;
    }
    final track = await share.start(
      onStoppedExternally: () {
        if (!_events.isClosed) {
          _events.add(const MeetingScreenShareChanged(isSharing: false));
        }
      },
    );
    await _sfuSession?.publishTrack(track, kind: 'screen');
    final stream = share.stream;
    if (stream != null) {
      for (final link in _links.values) {
        await link.setLocalTrack(track, stream);
        await link.requestNegotiation();
      }
    }
    if (!_events.isClosed) {
      _events.add(
        MeetingScreenShareChanged(
          isSharing: true,
          sharerId: _config.localParticipantId,
        ),
      );
    }
  }

  /// Stops local screen sharing and releases tracks + foreground service.
  Future<void> stopScreenShare() async {
    final share = _screenShare;
    if (share == null || !share.isSharing) return;
    await _sfuSession?.unpublishTrack(kind: 'screen');
    await share.stop();
    if (!_events.isClosed) {
      _events.add(const MeetingScreenShareChanged(isSharing: false));
    }
  }

  Future<void> _broadcastMuteState() async {
    final msg = ControlChannelMessage(
      type: 'mute',
      data: <String, dynamic>{
        'audioMuted': _media.isAudioMuted,
        'videoMuted': _media.isVideoMuted,
      },
    );
    for (final link in _links.values) {
      try {
        await link.sendControl(msg);
      } catch (_) {}
    }
  }

  Future<void> _adaptMediaForTopology() async {
    final isMultiOrCell =
        _participants.length >= 3 || _isCellular;
    await _media.adaptCapture(isMultiPartyOrCellular: isMultiOrCell);
    final maxBitrate = isMultiOrCell ? 450 : 1200;
    final maxFps = isMultiOrCell ? 24 : 30;
    for (final link in _links.values) {
      await link.setVideoSendLimits(
        maxBitrateKbps: maxBitrate,
        maxFramerate: maxFps,
      );
    }
  }

  Future<MeetingPeerLink?> _ensurePeerLink(
    String remoteId, {
    String? displayName,
  }) async {
    final existing = _links[remoteId];
    if (existing != null) return existing;

    _participants[remoteId] = MeetingParticipant(
      id: remoteId,
      displayName: displayName,
      isSelf: false,
      linkStatus: PeerLinkStatus.connecting,
    );
    _emitParticipants();

    final link = await _peers.create(
      localParticipantId: _config.localParticipantId,
      remoteParticipantId: remoteId,
      rtcConfig: _config.rtc,
      callbacks: MeetingPeerLinkCallbacks(
        onOffer: (sdp) => _sendTo(
          remoteId,
          (seq, ts) => OfferEnvelope(
            room: _roomCode,
            from: _config.localParticipantId,
            to: remoteId,
            seq: seq,
            ts: ts,
            data: <String, dynamic>{'sdp': sdp},
          ),
        ),
        onAnswer: (sdp) => _sendTo(
          remoteId,
          (seq, ts) => AnswerEnvelope(
            room: _roomCode,
            from: _config.localParticipantId,
            to: remoteId,
            seq: seq,
            ts: ts,
            data: <String, dynamic>{'sdp': sdp},
          ),
        ),
        onIceCandidate: (cand, sdpMid, sdpMLineIndex) => _sendTo(
          remoteId,
          (seq, ts) => IceEnvelope(
            room: _roomCode,
            from: _config.localParticipantId,
            to: remoteId,
            seq: seq,
            ts: ts,
            data: <String, dynamic>{
              'candidate': cand,
              if (sdpMid != null) 'sdpMid': sdpMid,
              if (sdpMLineIndex != null) 'sdpMLineIndex': sdpMLineIndex,
            },
          ),
        ),
        onRenegotiateRequested: () => _sendTo(
          remoteId,
          (seq, ts) => RenegotiateEnvelope(
            room: _roomCode,
            from: _config.localParticipantId,
            to: remoteId,
            seq: seq,
            ts: ts,
          ),
        ),
        onStatusChanged: (status) => _onLinkStatus(remoteId, status),
        onRemoteStream: (stream) {
          final current = _participants[remoteId];
          if (current == null) return;
          _participants[remoteId] = current.copyWith(remoteStream: stream);
          _emitParticipants();
        },
        onControlMessage: (msg) => _onControlMessage(remoteId, msg),
        onIceRestartExhausted: () => unawaited(_rejoinPeer(remoteId)),
      ),
    );

    _links[remoteId] = link;
    final stream = _media.stream;
    if (stream != null) {
      if (_media.audioTrack != null) {
        await link.setLocalTrack(_media.audioTrack!, stream);
      }
      if (_media.videoTrack != null) {
        await link.setLocalTrack(_media.videoTrack!, stream);
      }
    }
    _recomputeRoomState('peer $remoteId added');
    unawaited(_adaptMediaForTopology());
    if (link.isInitiator) {
      await link.start();
    }
    if (_media.isAudioMuted || _media.isVideoMuted) {
      try {
        await link.sendControl(
          ControlChannelMessage(
            type: 'mute',
            data: <String, dynamic>{
              'audioMuted': _media.isAudioMuted,
              'videoMuted': _media.isVideoMuted,
            },
          ),
        );
      } catch (_) {}
    }
    return link;
  }

  void _onLinkStatus(String remoteId, PeerLinkStatus status) {
    final current = _participants[remoteId];
    if (current != null) {
      _participants[remoteId] = current.copyWith(linkStatus: status);
      _emitParticipants();
    }
    _recomputeRoomState('peer $remoteId -> ${status.name}');
  }

  void _onControlMessage(String remoteId, ControlChannelMessage msg) {
    if (msg.type == 'mute') {
      final current = _participants[remoteId];
      if (current == null) return;
      _participants[remoteId] = current.copyWith(
        audioMuted: msg.data['audioMuted'] as bool?,
        videoMuted: msg.data['videoMuted'] as bool?,
      );
      _emitParticipants();
    }
  }

  Future<void> _rejoinPeer(String remoteId) async {
    await _removePeer(remoteId);
    if (_state != MeetingRoomState.ended && _state != MeetingRoomState.failed) {
      await _ensurePeerLink(remoteId);
    }
  }

  Future<void> _removePeer(String remoteId) async {
    _participants.remove(remoteId);
    final link = _links.remove(remoteId);
    if (link != null) {
      await link.close();
    }
    _emitParticipants();
    _recomputeRoomState('peer $remoteId removed');
    unawaited(_adaptMediaForTopology());
  }

  void _recomputeRoomState(String reason) {
    if (_state == MeetingRoomState.ended || _state == MeetingRoomState.failed) {
      return;
    }
    if (_links.isEmpty) {
      _transition(MeetingRoomState.waiting, reason);
      return;
    }
    final statuses = _links.values.map((l) => l.status).toList(growable: false);
    if (statuses.any((s) => s == PeerLinkStatus.connected)) {
      if (_signaling.currentState != SignalingConnectionState.connected) {
        _transition(MeetingRoomState.degraded, reason);
      } else {
        _transition(MeetingRoomState.connected, reason);
      }
    } else if (statuses.any((s) => s == PeerLinkStatus.connecting)) {
      _transition(MeetingRoomState.connecting, reason);
    } else if (statuses.every(
      (s) => s == PeerLinkStatus.disconnected || s == PeerLinkStatus.failed,
    )) {
      _transition(MeetingRoomState.reconnecting, reason);
    }
  }

  Future<void> _sendTo(
    String remoteId,
    SignalingEnvelope Function(int seq, int ts) build,
  ) async {
    final env = build(++_outgoingSeq, DateTime.now().millisecondsSinceEpoch);
    try {
      await _signaling.send(env);
    } catch (_) {
      // Signaling outages are surfaced via SignalingConnectionState -> degraded.
    }
  }

  void _emitParticipants() {
    if (!_events.isClosed) {
      _events.add(MeetingParticipantsChanged(participants));
    }
  }

  void _emitError(String message) {
    if (!_events.isClosed) {
      _events.add(MeetingErrorEvent(message));
    }
  }

  /// Strict teardown sequence:
  /// 1. Cancel signaling listeners & disconnect signaling
  /// 2. Close every [MeetingPeerLink] (timers -> data channel -> pc.close -> pc.dispose)
  /// 3. Stop and dispose local media tracks/stream
  /// 4. Invoke renderer disposal callback
  Future<void> leave({
    String reason = 'user left',
    bool toFailed = false,
  }) async {
    if (_state == MeetingRoomState.ended || _state == MeetingRoomState.failed) {
      return;
    }
    _transition(
      toFailed ? MeetingRoomState.failed : MeetingRoomState.ended,
      reason,
    );

    _handoverGraceTimer?.cancel();
    _handoverGraceTimer = null;
    await _statsSampler?.dispose();
    _statsSampler = null;

    await _envSub?.cancel();
    _envSub = null;
    await _sigStateSub?.cancel();
    _sigStateSub = null;
    await _sfuParticipantsSub?.cancel();
    _sfuParticipantsSub = null;
    await _sfuErrorsSub?.cancel();
    _sfuErrorsSub = null;
    await _sfuSession?.disconnect();
    _sfuSession = null;

    if (_signaling.currentState == SignalingConnectionState.connected) {
      try {
        await _signaling.send(
          LeaveEnvelope(
            room: _roomCode,
            from: _config.localParticipantId,
            seq: ++_outgoingSeq,
            ts: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      } catch (_) {}
    }
    await _signaling.disconnect();

    for (final link in _links.values.toList(growable: false)) {
      await link.close();
    }
    _links.clear();
    _participants.clear();

    await _screenShare?.stop();
    await _media.dispose();
    if (_audioRouter != null) {
      await _audioRouter.dispose();
    }
    if (_config.wakelock != null) {
      await _config.wakelock!.release();
    }
    if (_config.onDisposeRenderers != null) {
      await _config.onDisposeRenderers!();
    }
  }
}

