import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_webrtc/flutter_webrtc.dart'
    show
        MediaDeviceInfo,
        MediaStream,
        MediaStreamTrack,
        RTCDegradationPreference;

import '../config/media_config.dart';
import '../config/p2p_config.dart';
import '../data/frame.dart';
import '../errors/p2p_exception.dart';
import '../events/room_events.dart';
import '../media/media_controller.dart';
import '../models/data_types.dart';
import '../models/enums.dart';
import '../models/invitation.dart';
import '../models/participant_info.dart';
import '../models/room_info.dart';
import '../peer/peer_link.dart';
import '../security/fingerprint.dart';
import '../security/room_key.dart';
import '../security/secure_ids.dart';
import '../security/signal_authenticator.dart';
import '../services/annotation_service.dart';
import '../services/remote_control_service.dart';
import '../services/room_extension.dart';
import '../services/screen_share_service.dart';
import '../services/service_host.dart';
import '../services/share_models.dart';
import '../signaling/signaling_adapter.dart';
import '../transfer/file_transfer.dart';
import '../util/async_lock.dart';
import '../util/event_hub.dart';
import 'member.dart';

/// A live room: membership, direct connections, media and data.
///
/// Instances are created by `P2PRooms.createRoom` and `P2PRooms.joinRoom`.
final class Room {
  Room._({
    required this.config,
    required this.id,
    required this.selfId,
    required bool isHost,
    required String hostId,
    required SignalAuthenticator auth,
    required int maxParticipants,
    required DateTime createdAt,
    required String? displayName,
    required Map<String, dynamic> metadata,
    required String? token,
    required bool requiresPassword,
    required JoinPolicy? joinPolicy,
    required void Function(Room room) onDisposed,
    required PeerChannelFactory peerFactory,
    required ScreenShareSettings screenSettings,
    ScreenShareBackend? screenShareBackend,
    Duration? approvalTimeout,
    Duration approvalExtra = Duration.zero,
    void Function()? onAwaitingApproval,
  })  : _peerFactory = peerFactory,
        _screenShareBackend = screenShareBackend,
        _screenSettings = screenSettings,
        _approvalTimeout = approvalTimeout,
        _approvalExtra = approvalExtra,
        _onAwaitingApproval = onAwaitingApproval,
        _isHost = isHost,
        _hostId = hostId,
        _auth = auth,
        _maxParticipants = maxParticipants,
        _createdAt = createdAt,
        _token = token,
        _requiresPassword = requiresPassword,
        _joinPolicy = joinPolicy,
        _onDisposed = onDisposed,
        _events = EventHub<RoomEvent>(maxBuffered: config.eventBufferSize),
        _media = MediaController(config.media) {
    _members[selfId] = Member(
      id: selfId,
      order: isHost ? 0 : -1,
      joinedAt: DateTime.now(),
      displayName: displayName,
      metadata: metadata,
    );
  }

  /// Configuration the room runs with.
  final P2PConfig config;

  /// Room identifier.
  final String id;

  /// Local participant identifier.
  final String selfId;

  final PeerChannelFactory _peerFactory;
  final SignalAuthenticator _auth;
  final EventHub<RoomEvent> _events;
  final MediaController _media;
  late final FileTransferService _files =
      FileTransferService(config: config.data, host: _RoomFileHost(this));
  final Map<String, Member> _members = <String, Member>{};
  final Map<String, _PendingJoin> _pendingJoins = <String, _PendingJoin>{};
  final Set<String> _approvedJoins = <String>{};
  final Map<String, RoomExtension> _extensions = <String, RoomExtension>{};
  final Set<String> _codesAnnounced = <String>{};
  ScreenShareSettings _screenSettings;
  Duration? _approvalTimeout;
  final Duration _approvalExtra;
  void Function()? _onAwaitingApproval;
  MediaScreenCapture? _screenPublished;
  ScreenCaptureOptions? _screenOptions;
  late final _RoomServices _services = _RoomServices(this);

  final ScreenShareBackend? _screenShareBackend;

  /// Screen sharing: slots, start and stop, pause, remote streams.
  late final ScreenShareService screenShare = ScreenShareService(
    host: _services,
    backend: _screenShareBackend ?? _services,
    settings: _screenSettings,
    onShareEnded: _onShareEnded,
  );

  /// Remote control of shared screens, with explicit consent.
  late final RemoteControlService remoteControl =
      RemoteControlService(host: _services, screen: screenShare);

  /// Drawing and laser pointer over shared screens.
  late final AnnotationService annotations =
      AnnotationService(host: _services, screen: screenShare);
  final AsyncLock _signalLock = AsyncLock();
  final Map<String, List<VerifiedSignal>> _early =
      <String, List<VerifiedSignal>>{};
  final Map<String, int> _lastUnreliable = <String, int>{};
  final Random _random = Random();
  final String? _token;
  final bool _requiresPassword;
  final JoinPolicy? _joinPolicy;
  final void Function(Room room) _onDisposed;

  bool _isHost;
  String _hostId;
  int _maxParticipants;
  DateTime _createdAt;
  int _nextOrder = 1;
  int _rosterRevision = 0;
  RoomState _state = RoomState.connecting;
  RoomConnectionState _aggregate = RoomConnectionState.connecting;
  Timer? _heartbeat;
  StreamSubscription<SignalingMessage>? _adapterSubscription;
  StreamSubscription<P2PException>? _mediaSubscription;
  Completer<void>? _joined;
  Completer<String>? _hostFound;
  bool _joinedOnce = false;

  SignalingAdapter get _adapter => config.signaling;

  Member get _self => _members[selfId]!;

  /// Stream of room events. Every listener has its own bounded buffer.
  Stream<RoomEvent> get events => _events.stream;

  /// Events discarded because a listener was too slow.
  int get droppedEvents => _events.droppedEvents;

  /// Lifecycle state.
  RoomState get state => _state;

  /// Whether the local participant currently administers the room.
  bool get isHost => _isHost;

  /// Current host participant identifier.
  String get hostId => _hostId;

  /// Snapshot of the room.
  RoomInfo get info => RoomInfo(
        id: id,
        hostId: _hostId,
        selfId: selfId,
        maxParticipants: _maxParticipants,
        createdAt: _createdAt,
        state: _state,
        connectionState: _aggregate,
        participants: participants,
      );

  /// All participants including the local one, ordered by join order.
  List<ParticipantInfo> get participants {
    final list = _members.values
        .map((Member m) => m.toInfo(hostId: _hostId, selfId: selfId))
        .toList()
      ..sort((ParticipantInfo a, ParticipantInfo b) =>
          a.joinOrder.compareTo(b.joinOrder));
    return List<ParticipantInfo>.unmodifiable(list);
  }

  /// Invitation addressed to the current host. Contains the room secret (any
  /// participant can issue it, so it keeps working after host migration).
  Invitation get invitation => Invitation(
        roomId: id,
        hostId: _hostId,
        token: _token,
        requiresPassword: _requiresPassword,
        approvalSeconds: _approvalTimeout?.inSeconds,
        hints: _adapter.invitationHints,
      );

  /// Local preview stream (audio and video tracks), if any are active.
  MediaStream? get localStream => _media.stream;

  /// Fires when the set of media devices changes (a device was plugged in or
  /// removed); refresh `devices()` and the device pickers when it does.
  Stream<void> get deviceChanges => _media.deviceChanges;

  /// Remote streams by participant identifier.
  Map<String, MediaStream> get remoteStreams => <String, MediaStream>{
        for (final m in _members.values)
          if (m.remoteStream != null) m.id: m.remoteStream!,
      };

  /// Whether the local microphone is published.
  bool get audioEnabled => _media.audioEnabled;

  /// Whether the local microphone is muted.
  bool get audioMuted => _media.audioMuted;

  /// Whether the local camera is published.
  bool get videoEnabled => _media.videoEnabled;

  // ---------------------------------------------------------------- creation

  /// Creates a room as host. Used by the facade.
  /// [screenShareBackend] replaces the media side of screen sharing. It is a
  /// seam for tests and custom capture pipelines; the default captures the
  /// screen of this device and publishes it to every peer connection.
  static Future<Room> createAsHost({
    required P2PConfig config,
    required RoomOptions options,
    required void Function(Room room) onDisposed,
    PeerChannelFactory? peerFactory,
    ScreenShareBackend? screenShareBackend,
  }) async {
    options.validate();
    final roomId = options.roomId == null
        ? SecureIds.roomId()
        : SecureIds.normalizeRoomId(options.roomId!);
    if (!SecureIds.isValidRoomId(roomId)) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'roomId must be 3..64 characters of A-Z, 0-9, - or _');
    }
    final selfId = SecureIds.participantId();
    final password = options.password;
    final token = password == null ? SecureIds.token() : null;
    final key = await RoomKey.deriveAsync(password ?? token!, roomId,
        iterations: password != null
            ? RoomKey.passwordIterations
            : RoomKey.tokenIterations);
    final room = Room._(
      config: config,
      id: roomId,
      selfId: selfId,
      isHost: true,
      hostId: selfId,
      auth: SignalAuthenticator(
          roomId: roomId, key: key, maxAge: config.signalMaxAge),
      maxParticipants: options.maxParticipants,
      createdAt: DateTime.now(),
      displayName: options.displayName,
      metadata: options.metadata,
      token: token,
      requiresPassword: password != null,
      joinPolicy: options.joinPolicy,
      onDisposed: onDisposed,
      peerFactory: peerFactory ?? PeerLink.create,
      screenSettings: options.screenShare,
      screenShareBackend: screenShareBackend,
      approvalTimeout: options.requireApproval ? options.approvalTimeout : null,
    );
    try {
      await room._startAsHost(options);
    } catch (_) {
      await room._dispose(emitFinal: false);
      await room._events.close();
      rethrow;
    }
    return room;
  }

  /// Joins a room. Used by the facade.
  static Future<Room> joinAsGuest({
    required P2PConfig config,
    required String roomId,
    required String? hostId,
    required String secret,
    required bool secretIsPassword,
    required Map<String, dynamic> hints,
    required JoinOptions options,
    required void Function(Room room) onDisposed,
    PeerChannelFactory? peerFactory,
    ScreenShareBackend? screenShareBackend,
    int approvalSeconds = 0,
    void Function()? onAwaitingApproval,
  }) async {
    final normalized = SecureIds.normalizeRoomId(roomId);
    if (!SecureIds.isValidRoomId(normalized)) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'Invalid room identifier');
    }
    final selfId = SecureIds.participantId();
    final key = await RoomKey.deriveAsync(secret, normalized,
        iterations: secretIsPassword
            ? RoomKey.passwordIterations
            : RoomKey.tokenIterations);
    final room = Room._(
      config: config,
      id: normalized,
      selfId: selfId,
      isHost: false,
      hostId: hostId ?? '',
      auth: SignalAuthenticator(
          roomId: normalized, key: key, maxAge: config.signalMaxAge),
      maxParticipants: 2,
      createdAt: DateTime.now(),
      displayName: options.displayName,
      metadata: options.metadata,
      token: secretIsPassword ? null : secret,
      requiresPassword: secretIsPassword,
      joinPolicy: null,
      onDisposed: onDisposed,
      peerFactory: peerFactory ?? PeerLink.create,
      screenSettings: const ScreenShareSettings(),
      screenShareBackend: screenShareBackend,
      approvalExtra: Duration(seconds: approvalSeconds.clamp(0, 600)),
      onAwaitingApproval: onAwaitingApproval,
    );
    try {
      await room._startAsGuest(options, hints);
    } catch (_) {
      await room._dispose(emitFinal: false);
      await room._events.close();
      rethrow;
    }
    return room;
  }

  Future<void> _startAsHost(RoomOptions options) async {
    await _adapter.connect(SignalingSession(
        roomId: id, selfId: selfId, isHost: true));
    _listen();
    await _startInitialMedia(options.audioEnabled, options.videoEnabled);
    _state = RoomState.open;
    _startHeartbeat();
    _updateAggregate(silent: true);
    _emit(RoomCreated(roomId: id, room: info));
  }

  Future<void> _startAsGuest(
      JoinOptions options, Map<String, dynamic> hints) async {
    await _adapter.connect(SignalingSession(
        roomId: id, selfId: selfId, isHost: false, hints: hints));
    _listen();
    final joined = _joined = Completer<void>();
    final deadline =
        DateTime.now().add(config.joinTimeout + _approvalExtra);
    if (_hostId.isEmpty) {
      _hostId = await _discoverHost(deadline);
    }
    final host = Member(
        id: _hostId, order: 0, joinedAt: DateTime.now())
      ..state = ParticipantConnectionState.connecting;
    _members[_hostId] = host;
    await _connectTo(host);
    final remaining = deadline.difference(DateTime.now());
    try {
      await joined.future.timeout(remaining.isNegative
          ? const Duration(milliseconds: 1)
          : remaining);
    } on TimeoutException {
      throw const P2PException(P2PErrorCode.joinTimeout,
          'The host did not answer. Check the invitation, the secret and the network.');
    }
    _joinedOnce = true;
    _state = RoomState.open;
    await _startInitialMedia(options.audioEnabled, options.videoEnabled);
    _startHeartbeat();
    _updateAggregate(silent: true);
    _emit(RoomJoined(roomId: id, room: info));
  }

  Future<String> _discoverHost(DateTime deadline) async {
    final caps = _adapter.capabilities;
    if (!caps.supportsBroadcast) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'This signaling adapter cannot discover the host; use an invitation');
    }
    final found = _hostFound = Completer<String>();
    while (!found.isCompleted && DateTime.now().isBefore(deadline)) {
      try {
        await _sendSealed(SignalingAdapter.broadcastTarget, SignalKind.hostQuery,
            <String, dynamic>{});
      } catch (error) {
        _log('hostQuery failed: $error');
      }
      await Future.any<void>(<Future<void>>[
        found.future.then<void>((_) {}),
        Future<void>.delayed(const Duration(seconds: 2)),
      ]);
    }
    if (!found.isCompleted) {
      throw const P2PException(P2PErrorCode.joinTimeout,
          'No host answered for this room identifier');
    }
    return found.future;
  }

  Future<void> _startInitialMedia(bool audio, bool video) async {
    _mediaSubscription = _media.failures.listen((P2PException error) {
      _emit(ConnectionError(roomId: id, error: error));
    });
    // A missing permission or a busy camera must not cost the whole
    // meeting: join without that device and report the problem.
    if (audio) {
      try {
        await enableAudio();
      } catch (error) {
        _log('microphone could not start: $error');
        _emitError(error);
      }
    }
    if (video) {
      try {
        await enableVideo();
      } catch (error) {
        _log('camera could not start: $error');
        _emitError(error);
      }
    }
  }

  void _listen() {
    _adapterSubscription = _adapter.messages.listen(
      (SignalingMessage message) => _onEnvelope(message.signal),
      onError: (Object error) {
        _emit(ConnectionError(
            roomId: id,
            error: error is P2PException
                ? error
                : P2PException(P2PErrorCode.signalingFailure,
                    'Signaling failure', cause: error)));
      },
    );
  }

  // --------------------------------------------------------------- signaling

  Future<void> _sendSealed(
      String target, SignalKind kind, Map<String, dynamic> body) {
    final envelope = _auth.seal(
        from: selfId, to: target, kind: kind, body: body);
    return _route(target, kind, envelope);
  }

  Future<void> _route(
      String target, SignalKind kind, Map<String, dynamic> envelope) async {
    final member = _members[target];
    final link = member?.link;
    if (link != null && link.controlOpen) {
      final trusted = link.status == LinkStatus.connected &&
          !member!.recovering &&
          DateTime.now().isAfter(member.outOfBandUntil);
      if (trusted) {
        try {
          await link.sendControl(<String, dynamic>{'t': 'sig', 'e': envelope});
          return;
        } catch (error) {
          _log('in-band signaling to $target failed: $error');
        }
      } else {
        // The data channel may still look open on a dead transport (SCTP
        // notices late), so it cannot be the only route for the messages
        // that repair it. Send both ways; the receiver drops the duplicate
        // by its nonce.
        unawaited(link
            .sendControl(<String, dynamic>{'t': 'sig', 'e': envelope})
            .catchError((Object _) {}));
      }
    }
    final caps = _adapter.capabilities;
    if (caps.canReachAnyPeer || target == _hostId || _isHost ||
        target == SignalingAdapter.broadcastTarget) {
      await _adapter.sendSignal(target, envelope);
      return;
    }
    final hostLink = _members[_hostId]?.link;
    if (hostLink != null && hostLink.controlOpen) {
      await hostLink
          .sendControl(<String, dynamic>{'t': 'relay', 'to': target, 'e': envelope});
      return;
    }
    throw P2PException(
        P2PErrorCode.signalingFailure, 'No signaling route to the participant',
        peerId: target);
  }

  void _onEnvelope(Object? envelope) {
    final verified = _auth.open(envelope);
    if (verified == null) {
      _log('dropped a signal that failed authentication');
      return;
    }
    if (verified.to != selfId && verified.to != SignalingAdapter.broadcastTarget) {
      return;
    }
    if (verified.from == selfId) return;
    unawaited(_signalLock.run(() => _handleSignal(verified)).catchError(
        (Object error) => _emitError(error, peerId: verified.from)));
  }

  Future<void> _handleSignal(VerifiedSignal signal) async {
    if (_state == RoomState.closing || _state == RoomState.closed) return;
    switch (signal.kind) {
      case SignalKind.hostQuery:
        if (_isHost && _state == RoomState.open) {
          await _sendSealed(
              signal.from, SignalKind.hostInfo, <String, dynamic>{});
        }
      case SignalKind.hostInfo:
        final found = _hostFound;
        if (found != null && !found.isCompleted) found.complete(signal.from);
      case SignalKind.pending:
        if (signal.from == _hostId && !_joinedOnce) {
          final callback = _onAwaitingApproval;
          _onAwaitingApproval = null;
          callback?.call();
        }
      case SignalKind.reject:
        final pending = _joined;
        if (pending != null && !pending.isCompleted && signal.from == _hostId) {
          final reason = signal.body['reason'];
          pending.completeError(P2PException(
              reason == 'roomFull'
                  ? P2PErrorCode.roomFull
                  : P2PErrorCode.joinDenied,
              reason == 'roomFull'
                  ? 'The room is full'
                  : 'The host denied the request'));
        }
      case SignalKind.offer:
        await _onOffer(signal);
      case SignalKind.answer:
        final answerLink = _members[signal.from]?.link;
        final answerSdp = signal.body['sdp'];
        final answerNegotiation = signal.body['n'];
        if (answerLink != null &&
            answerLink.isInitiator &&
            signal.body['g'] == answerLink.generation &&
            answerSdp is String) {
          await answerLink.handleAnswer(answerSdp,
              negotiation: answerNegotiation is int ? answerNegotiation : null);
        }
      case SignalKind.restart:
        final restartMember = _members[signal.from];
        final restartLink = restartMember?.link;
        if (restartMember != null &&
            restartLink != null &&
            restartLink.isInitiator &&
            signal.body['g'] == restartLink.generation) {
          _log('${signal.from} asked for an ICE restart');
          _kickRestart(restartMember);
        }
      case SignalKind.candidate:
        final candidateMember = _members[signal.from];
        if (candidateMember == null) {
          _bufferEarly(signal);
          return;
        }
        final candidateLink = candidateMember.link;
        if (candidateLink != null &&
            signal.body['g'] == candidateLink.generation) {
          await candidateLink.handleCandidate(signal.body);
        }
    }
  }

  void _bufferEarly(VerifiedSignal signal) {
    final waitingForApproval = _pendingJoins.containsKey(signal.from);
    if (_isHost && signal.kind != SignalKind.offer && !waitingForApproval) return;
    final list = _early.putIfAbsent(signal.from, () => <VerifiedSignal>[]);
    if (_early.length > 16 || list.length > 48) return;
    list.add(signal);
    Timer(
        waitingForApproval
            ? (_approvalTimeout ?? Duration.zero) + const Duration(seconds: 20)
            : const Duration(seconds: 20),
        () => _early.remove(signal.from));
  }

  Future<void> _flushEarly() async {
    for (final sender in List<String>.of(_early.keys)) {
      if (!_members.containsKey(sender)) continue;
      final pending = _early.remove(sender)!;
      for (final signal in pending) {
        await _handleSignal(signal);
      }
    }
  }

  Future<void> _onOffer(VerifiedSignal signal) async {
    final sdp = signal.body['sdp'];
    final generation = signal.body['g'];
    if (sdp is! String || generation is! int) return;
    var member = _members[signal.from];
    if (member == null) {
      if (!_isHost) {
        _bufferEarly(signal);
        return;
      }
      final join = signal.body['join'];
      if (join is! Map) return;
      final approved = _approvedJoins.remove(signal.from);
      if (_approvalTimeout != null && !approved) {
        await _requestApproval(signal, Map<String, dynamic>.from(join));
        return;
      }
      member = await _admit(signal.from, Map<String, dynamic>.from(join),
          preApproved: approved);
      if (member == null) return;
    }
    var link = member.link;
    if (link != null && link.isInitiator) {
      _log('ignored an offer from a peer we initiate to');
      return;
    }
    if (link == null || generation > link.generation) {
      if (_isHost && signal.body['join'] is Map) member.pendingWelcome = true;
      _files.peerLost(member.id);
      if (link != null) _dropRemoteStream(member);
      await link?.close();
      member.generation = generation;
      link = await _createLink(member, initiator: false, generation: generation);
      member.link = link;
      _setState(member, ParticipantConnectionState.connecting);
      await _publishTracksTo(link, negotiate: false);
    } else if (generation < link.generation) {
      return;
    }
    final negotiation = signal.body['n'];
    await link.handleOffer(sdp,
        negotiation: negotiation is int ? negotiation : null);
  }

  ({String? name, Map<String, dynamic> meta}) _parseJoin(
      Map<String, dynamic> join) {
    final name = join['name'];
    final meta = join['meta'];
    return (
      name: name is String && name.length <= 64 ? name : null,
      meta: meta is Map && jsonEncode(meta).length <= 4096
          ? Map<String, dynamic>.from(meta)
          : <String, dynamic>{},
    );
  }

  /// Host: parks a join request until the application approves or denies it.
  Future<void> _requestApproval(
      VerifiedSignal signal, Map<String, dynamic> join) async {
    final peerId = signal.from;
    final timeout = _approvalTimeout!;
    final existing = _pendingJoins[peerId];
    if (existing != null) {
      existing.signal = signal;
      return;
    }
    if (_members.length >= _maxParticipants || _pendingJoins.length >= 8) {
      await _reject(peerId, 'roomFull');
      return;
    }
    final parsed = _parseJoin(join);
    final policy = _joinPolicy;
    if (policy != null) {
      final allowed = await policy(JoinRequest(
        participantId: peerId,
        displayName: parsed.name,
        metadata: parsed.meta,
        currentParticipants: _members.length,
      ));
      if (!allowed) {
        await _reject(peerId, 'denied');
        return;
      }
    }
    final timer = Timer(timeout, () {
      if (_pendingJoins.remove(peerId) != null) {
        _early.remove(peerId);
        _fire(_reject(peerId, 'denied'));
        _emit(JoinRequestEnded(roomId: id, participantId: peerId));
      }
    });
    _pendingJoins[peerId] = _PendingJoin(signal, timer);
    if (_adapter.capabilities.canReachAnyPeer) {
      try {
        await _sendSealed(peerId, SignalKind.pending,
            <String, dynamic>{'s': timeout.inSeconds});
      } catch (error) {
        _log('could not tell $peerId that approval is pending: $error');
      }
    }
    _emit(JoinRequested(
      roomId: id,
      participantId: peerId,
      displayName: parsed.name,
      metadata: parsed.meta,
      approve: () => _approveJoin(peerId),
      deny: ([String reason = 'denied']) => _denyJoin(peerId, reason),
    ));
  }

  Future<void> _approveJoin(String peerId) async {
    final pending = _pendingJoins.remove(peerId);
    if (pending == null) return;
    pending.timer.cancel();
    _emit(JoinRequestEnded(roomId: id, participantId: peerId));
    if (_state != RoomState.open) return;
    if (_members.length >= _maxParticipants) {
      await _reject(peerId, 'roomFull');
      return;
    }
    _approvedJoins.add(peerId);
    await _signalLock.run(() async {
      await _onOffer(pending.signal);
      await _flushEarly();
    });
    _approvedJoins.remove(peerId);
  }

  Future<void> _denyJoin(String peerId, String reason) async {
    final pending = _pendingJoins.remove(peerId);
    if (pending == null) return;
    pending.timer.cancel();
    _early.remove(peerId);
    _log('join of $peerId denied: $reason');
    _emit(JoinRequestEnded(roomId: id, participantId: peerId));
    await _reject(peerId, 'denied');
  }

  Future<Member?> _admit(String peerId, Map<String, dynamic> join,
      {bool preApproved = false}) async {
    await _replaceStaleMember(peerId, _parseJoin(join).meta);
    if (_members.length >= _maxParticipants) {
      await _reject(peerId, 'roomFull');
      return null;
    }
    final parsed = _parseJoin(join);
    final displayName = parsed.name;
    final metadata = parsed.meta;
    final policy = _joinPolicy;
    if (policy != null && !preApproved) {
      final allowed = await policy(JoinRequest(
        participantId: peerId,
        displayName: displayName,
        metadata: metadata,
        currentParticipants: _members.length,
      ));
      if (!allowed) {
        await _reject(peerId, 'denied');
        return null;
      }
    }
    if (_members.length >= _maxParticipants) {
      await _reject(peerId, 'roomFull');
      return null;
    }
    final member = Member(
      id: peerId,
      order: _nextOrder++,
      joinedAt: DateTime.now(),
      displayName: displayName,
      metadata: metadata,
    )..pendingWelcome = true;
    _members[peerId] = member;
    _emit(ParticipantJoined(
        roomId: id,
        participant: member.toInfo(hostId: _hostId, selfId: selfId)));
    _fire(_broadcastRoster(except: peerId));
    return member;
  }

  /// A participant that rejoins after losing its connection arrives with a
  /// new identifier. When it carries the same client id (`cid` in its join
  /// metadata) as a member still waiting for recovery, that old entry is a
  /// ghost: remove it now instead of after the recovery attempts run out.
  Future<void> _replaceStaleMember(
      String peerId, Map<String, dynamic> metadata) async {
    final clientId = metadata['cid'];
    if (clientId is! String || clientId.isEmpty) return;
    for (final other in _members.values.toList()) {
      if (other.id == selfId || other.id == peerId) continue;
      if (other.metadata['cid'] != clientId) continue;
      _log('${other.id} rejoined as $peerId; removing the old entry');
      await _removeMember(other.id, ParticipantLeaveReason.connectionLost,
          broadcast: true);
    }
  }

  Future<void> _reject(String peerId, String reason) async {
    try {
      await _sendSealed(
          peerId, SignalKind.reject, <String, dynamic>{'reason': reason});
    } catch (error) {
      _log('could not send rejection: $error');
    }
  }

  // ------------------------------------------------------------------- links

  Future<PeerChannel> _createLink(Member member,
      {required bool initiator, required int generation}) {
    member.streams = <String, MediaStream>{};
    final caps = _adapter.capabilities;
    final viaRelay = !caps.canReachAnyPeer && member.id != _hostId && !_isHost;
    return _peerFactory(
      remoteId: member.id,
      isInitiator: initiator,
      generation: generation,
      ice: config.ice.forAttempt(member.failedAttempts),
      data: config.data,
      trickle: caps.supportsTrickleIce || viaRelay,
      receiveAudio: config.media.receiveAudio,
      receiveVideo: config.media.receiveVideo,
      answerTimeout: config.joinTimeout + _approvalExtra,
      handlers: PeerLinkHandlers(
        onSignal: (SignalKind kind, Map<String, dynamic> body) =>
            _sendLinkSignal(member, kind, body),
        onStatus: (LinkStatus status) =>
            _onLinkStatus(member, generation, status),
        onControl: (Map<String, dynamic> message) =>
            _onControl(member, generation, message),
        onData: (DataFrame frame, DataReliability how) =>
            _onFrame(member, generation, frame, how),
        onRemoteStream: (MediaStream stream) =>
            _onRemoteStream(member, generation, stream),
        onControlOpen: () => _onControlOpen(member, generation),
        onError: (P2PException error) =>
            _emit(ConnectionError(
                roomId: id, error: error, participantId: member.id)),
      ),
    );
  }

  Future<void> _connectTo(Member member) async {
    member.generation += 1;
    final link = await _createLink(member,
        initiator: true, generation: member.generation);
    member.link = link;
    _setState(member, ParticipantConnectionState.connecting);
    await _publishTracksTo(link, negotiate: false);
    unawaited(link.start().catchError(
        (Object error) => _emitError(error, peerId: member.id)));
  }

  Future<void> _sendLinkSignal(
      Member member, SignalKind kind, Map<String, dynamic> body) {
    var payload = body;
    if (kind == SignalKind.offer &&
        !_isHost &&
        !_joinedOnce &&
        member.id == _hostId) {
      payload = <String, dynamic>{
        ...body,
        'join': <String, dynamic>{
          'name': _self.displayName,
          'meta': _self.metadata,
        },
      };
    }
    return _sendSealed(member.id, kind, payload);
  }

  bool _stale(Member member, int generation) =>
      member.removed ||
      member.generation != generation ||
      _state == RoomState.closing ||
      _state == RoomState.closed;

  void _onLinkStatus(Member member, int generation, LinkStatus status) {
    if (_stale(member, generation)) return;
    switch (status) {
      case LinkStatus.connected:
        member.graceTimer?.cancel();
        member.everConnected = true;
        _setState(member, ParticipantConnectionState.connected);
        final waiter = member.connectedWaiter;
        if (waiter != null && !waiter.isCompleted) waiter.complete(true);
      case LinkStatus.connecting:
        if (member.state == ParticipantConnectionState.idle) {
          _setState(member, ParticipantConnectionState.connecting);
        }
      case LinkStatus.disconnected:
        member.graceTimer?.cancel();
        member.graceTimer = Timer(const Duration(seconds: 4), () {
          if (!_stale(member, generation) &&
              member.link?.status == LinkStatus.disconnected) {
            _onLinkDown(member);
          }
        });
      case LinkStatus.failed:
        _onLinkDown(member);
      case LinkStatus.closed:
        break;
    }
    _updateAggregate();
  }

  void _onLinkDown(Member member) {
    if (member.recovering || member.removed) return;
    member.recovering = true;
    member.healthCheckSince = DateTime.now();
    member.outOfBandUntil = DateTime.now().add(const Duration(seconds: 30));
    _fire(_recover(member), peerId: member.id);
  }

  /// Whether the link to [member] carries traffic right now: the transport
  /// is up and control messages (pongs at least) arrived recently and after
  /// the last suspicion, so a link that only *looks* connected after a
  /// network change does not count.
  bool _linkHealthy(Member member) {
    final link = member.link;
    if (link == null || link.status != LinkStatus.connected) return false;
    final activity = link.lastControlActivity;
    return activity.isAfter(member.healthCheckSince) &&
        DateTime.now().difference(activity) < config.heartbeatTimeout;
  }

  /// Restarts ICE on an initiator link right away (rate limited), and makes
  /// sure the recovery loop watches the result.
  void _kickRestart(Member member) {
    final link = member.link;
    if (link == null || member.removed || _state != RoomState.open) return;
    final now = DateTime.now();
    member.outOfBandUntil = now.add(const Duration(seconds: 30));
    if (link.isInitiator &&
        now.difference(member.lastRestartKick) > const Duration(seconds: 3)) {
      member.lastRestartKick = now;
      member.healthCheckSince = now;
      unawaited(link.restartIce().catchError(
          (Object error) => _emitError(error, peerId: member.id)));
    }
    _onLinkDown(member);
  }

  /// Asks the initiator of the link to [member] to restart ICE.
  Future<void> _requestRestart(Member member) async {
    final link = member.link;
    if (link == null || link.isInitiator) return;
    try {
      await _sendSealed(member.id, SignalKind.restart,
          <String, dynamic>{'g': link.generation});
    } catch (error) {
      _log('could not ask ${member.id} for a restart: $error');
    }
  }

  /// Repairs every connection after the device changed networks (Wi-Fi to
  /// mobile data, a new access point, or connectivity coming back).
  ///
  /// Signaling sockets are reopened when the adapter supports it, initiator
  /// links restart ICE immediately, and responder links ask their initiator
  /// to do so; the regular recovery then watches every link. Links that
  /// still work are back to "connected" within a heartbeat or two.
  Future<void> reconnect() async {
    if (_state != RoomState.open) return;
    _log('reconnecting after a network change');
    final adapter = _adapter;
    if (adapter is ReconnectableSignaling) {
      try {
        await (adapter as ReconnectableSignaling).reconnect();
      } catch (error) {
        _log('signaling reconnect failed: $error');
      }
    }
    for (final member in _members.values.toList()) {
      if (member.id == selfId || member.removed) continue;
      final link = member.link;
      if (link == null) continue;
      member.lastRestartKick = DateTime.fromMillisecondsSinceEpoch(0);
      member.healthCheckSince = DateTime.now();
      if (link.isInitiator) {
        _kickRestart(member);
      } else {
        member.outOfBandUntil =
            DateTime.now().add(const Duration(seconds: 30));
        _onLinkDown(member);
        _fire(_requestRestart(member), peerId: member.id);
      }
    }
  }

  bool _gone(Member member) =>
      member.removed ||
      _state == RoomState.closing ||
      _state == RoomState.closed;

  Future<void> _recover(Member member) async {
    final policy = config.retry;
    _setState(member, ParticipantConnectionState.reconnecting);
    _updateAggregate();
    for (var attempt = 1; attempt <= policy.maxAttempts; attempt++) {
      if (_gone(member)) return;
      final delay = policy.delayFor(attempt, random: _random);
      _emit(Reconnecting(
          roomId: id,
          participantId: member.id,
          attempt: attempt,
          delay: delay));
      await Future<void>.delayed(delay);
      if (_gone(member)) return;
      if (_linkHealthy(member)) {
        _recovered(member);
        return;
      }
      member.failedAttempts = attempt - 1;
      if (config.ice.relayFallbackAfter > 0 &&
          member.failedAttempts == config.ice.relayFallbackAfter &&
          config.ice.hasTurn) {
        _log('${member.id}: direct paths failed, using the TURN relay');
      }
      final waiter = member.connectedWaiter = Completer<bool>();
      try {
        final link = member.link;
        if (link != null && link.isInitiator) {
          member.outOfBandUntil =
              DateTime.now().add(const Duration(seconds: 30));
          if (attempt <= policy.iceRestartAttempts) {
            // Skip when a restart was just kicked (network change or a
            // request from the other side) so the two do not cancel out.
            final now = DateTime.now();
            if (now.difference(member.lastRestartKick) >
                const Duration(seconds: 3)) {
              member.lastRestartKick = now;
              unawaited(link.restartIce().catchError(
                  (Object error) => _emitError(error, peerId: member.id)));
            }
          } else {
            await _rebuild(member);
          }
        } else if (link != null) {
          // Only the initiator can restart ICE; ask it to, over the
          // signaling server, instead of waiting for it to notice.
          await _requestRestart(member);
        } else if (link == null && member.order > _self.order) {
          _log('waiting for ${member.id} to reconnect');
        } else if (link == null) {
          await _connectTo(member);
        }
      } catch (error) {
        _emitError(error, peerId: member.id);
      }
      final ok = await waiter.future
          .timeout(config.connectTimeout, onTimeout: () => false);
      if (ok) {
        _recovered(member);
        return;
      }
    }
    member.recovering = false;
    _recoveryExhausted(member);
  }

  void _recovered(Member member) {
    member.recovering = false;
    member.failedAttempts = 0;
    member.outOfBandUntil = DateTime.now().add(const Duration(seconds: 5));
    _setState(member, ParticipantConnectionState.connected);
    _emit(Reconnected(roomId: id, participantId: member.id));
    _updateAggregate();
  }

  Future<void> _rebuild(Member member) async {
    final old = member.link;
    member.link = null;
    _files.peerLost(member.id);
    _dropRemoteStream(member);
    await old?.close();
    await _connectTo(member);
  }

  void _recoveryExhausted(Member member) {
    if (_gone(member)) return;
    _emit(ConnectionError(
      roomId: id,
      participantId: member.id,
      error: P2PException(P2PErrorCode.connectionFailed,
          'The connection could not be recovered',
          peerId: member.id),
    ));
    if (member.id == _hostId && !_isHost) {
      _fire(_onHostLost());
    } else if (_isHost) {
      _fire(_removeMember(member.id, ParticipantLeaveReason.connectionLost,
          broadcast: true));
    } else {
      _setState(member, ParticipantConnectionState.failed);
      _updateAggregate();
    }
  }

  // ------------------------------------------------------------- control I/O

  void _onControlOpen(Member member, int generation) {
    if (_stale(member, generation)) return;
    _fire(_afterControlOpen(member), peerId: member.id);
  }

  Future<void> _afterControlOpen(Member member) async {
    final link = member.link;
    if (link == null) return;
    try {
      if (_isHost && member.pendingWelcome) {
        member.pendingWelcome = false;
        await link.sendControl(<String, dynamic>{
          't': 'welcome',
          'you': member.order,
          ..._rosterJson(),
        });
      }
      await link.sendControl(_mediaMessage());
      _announceSecurityCode(member, link);
      screenShare.onMemberJoined(member.id);
      remoteControl.onMemberJoined(member.id);
      annotations.onMemberJoined(member.id);
      final info = member.toInfo(hostId: _hostId, selfId: selfId);
      for (final extension in _extensions.values.toList()) {
        _guardExtension(extension, () => extension.onParticipantJoined(info));
      }
    } catch (error) {
      _emitError(error, peerId: member.id);
    }
  }

  void _announceSecurityCode(Member member, PeerChannel link) {
    final prints = link.fingerprints;
    if (prints == null) return;
    final key = '${member.id}|${link.generation}';
    if (!_codesAnnounced.add(key)) return;
    _emit(SecurityCodeAvailable(
        roomId: id,
        participantId: member.id,
        code: securityCodeFor(prints.local, prints.remote)));
  }

  /// Short code that both ends of the connection with [participantId] show;
  /// null until that connection exists. Compare it out of band to detect a
  /// tampered signaling channel.
  String? securityCode(String participantId) {
    final prints = _members[participantId]?.link?.fingerprints;
    return prints == null ? null : securityCodeFor(prints.local, prints.remote);
  }

  Map<String, dynamic> _mediaMessage() => <String, dynamic>{
        't': 'media',
        'a': _media.audioEnabled,
        'am': _media.audioMuted,
        'v': _media.videoEnabled,
      };

  Map<String, dynamic> _rosterJson() => <String, dynamic>{
        'rev': ++_rosterRevision,
        'host': _hostId,
        'room': <String, dynamic>{
          'max': _maxParticipants,
          'created': _createdAt.millisecondsSinceEpoch,
          'scr': _screenSettings.toJson(),
          if (_approvalTimeout != null) 'ap': _approvalTimeout!.inSeconds,
        },
        'm': _members.values.map((Member m) => m.toJson()).toList(),
      };

  Future<void> _broadcastRoster({String? except}) async {
    final message = <String, dynamic>{'t': 'roster', ..._rosterJson()};
    await _broadcastControl(message, except: except);
  }

  Future<void> _broadcastControl(Map<String, dynamic> message,
      {String? except}) async {
    final sends = <Future<void>>[];
    for (final member in _members.values) {
      if (member.id == selfId || member.id == except) continue;
      final link = member.link;
      if (link != null && link.controlOpen) {
        sends.add(link.sendControl(message).catchError((Object error) {
          _log('control send to ${member.id} failed: $error');
        }));
      }
    }
    await Future.wait<void>(sends);
  }

  void _onControl(Member member, int generation, Map<String, dynamic> message) {
    if (_stale(member, generation)) return;
    if (member.recovering && _linkHealthy(member)) {
      // Traffic flows again (for example after an ICE restart that kept the
      // transport "connected" the whole time).
      final waiter = member.connectedWaiter;
      if (waiter != null && !waiter.isCompleted) waiter.complete(true);
    }
    switch (message['t']) {
      case 'ping':
        final link = member.link;
        if (link != null) {
          unawaited(link
              .sendControl(<String, dynamic>{'t': 'pong'})
              .catchError((Object _) {}));
        }
      case 'pong':
        break;
      case 'welcome':
        if (member.id == _hostId && !_joinedOnce) {
          _fire(_applyRoster(message, initial: true));
        }
      case 'roster':
        if (member.id == _hostId) _fire(_applyRoster(message));
      case 'media':
        _onMediaState(member, message);
      case 'sig':
        _onEnvelope(message['e']);
      case 'relay':
        _onRelay(member, message);
      case 'leave':
        _fire(_removeMember(member.id, ParticipantLeaveReason.left,
            broadcast: _isHost));
      case 'close':
        if (member.id == _hostId) {
          _fire(_closedByHost());
        }
      case 'host':
        _onHostAnnouncement(member, message);
    }
  }

  void _onRelay(Member from, Map<String, dynamic> message) {
    if (!_isHost) return;
    final to = message['to'];
    final envelope = message['e'];
    if (to is! String || envelope is! Map) return;
    final link = _members[to]?.link;
    if (link == null || !link.controlOpen) return;
    unawaited(link
        .sendControl(<String, dynamic>{'t': 'sig', 'e': envelope})
        .catchError((Object error) => _log('relay to $to failed: $error')));
  }

  Future<void> _applyRoster(Map<String, dynamic> message,
      {bool initial = false}) async {
    final list = message['m'];
    if (list is! List) return;
    final room = message['room'];
    if (room is Map) {
      final max = room['max'];
      final created = room['created'];
      if (max is int && max >= 2 && max <= 32) _maxParticipants = max;
      if (created is int) {
        _createdAt = DateTime.fromMillisecondsSinceEpoch(created);
      }
      _screenSettings = ScreenShareSettings.fromJson(room['scr']);
      screenShare.applySettings(_screenSettings);
      final ap = room['ap'];
      if (!_isHost) {
        _approvalTimeout =
            ap is int && ap >= 5 && ap <= 600 ? Duration(seconds: ap) : null;
      }
    }
    final host = message['host'];
    if (host is String && host != _hostId) _setHost(host);
    final seen = <String>{};
    final added = <Member>[];
    for (final entry in list) {
      if (entry is! Map) continue;
      final peerId = entry['id'];
      final order = entry['o'];
      final joined = entry['j'];
      if (peerId is! String || order is! int || joined is! int) continue;
      seen.add(peerId);
      final name = entry['n'];
      final meta = entry['x'];
      var member = _members[peerId];
      if (member == null) {
        member = Member(
          id: peerId,
          order: order,
          joinedAt: DateTime.fromMillisecondsSinceEpoch(joined),
          displayName: name is String && name.length <= 64 ? name : null,
          metadata: meta is Map && jsonEncode(meta).length <= 4096
              ? Map<String, dynamic>.from(meta)
              : <String, dynamic>{},
        );
        member.audioEnabled = entry['a'] == true;
        member.audioMuted = entry['am'] == true;
        member.videoEnabled = entry['v'] == true;
        _members[peerId] = member;
        added.add(member);
        _emit(ParticipantJoined(
            roomId: id,
            participant: member.toInfo(hostId: _hostId, selfId: selfId)));
      } else {
        member.order = order;
        if (peerId != selfId && !(member.link?.controlOpen ?? false)) {
          member.audioEnabled = entry['a'] == true;
          member.audioMuted = entry['am'] == true;
          member.videoEnabled = entry['v'] == true;
        }
      }
    }
    for (final peerId in List<String>.of(_members.keys)) {
      if (peerId != selfId && !seen.contains(peerId)) {
        await _removeMember(peerId, ParticipantLeaveReason.left);
      }
    }
    if (initial) {
      final joinedWaiter = _joined;
      if (joinedWaiter != null && !joinedWaiter.isCompleted) {
        joinedWaiter.complete();
      }
    }
    final myOrder = _self.order;
    for (final member in added) {
      if (member.id != selfId && member.order < myOrder && member.link == null) {
        try {
          await _connectTo(member);
        } catch (error) {
          _emitError(error, peerId: member.id);
        }
      }
    }
    await _signalLock.run(_flushEarly);
    _updateAggregate();
  }

  void _onMediaState(Member member, Map<String, dynamic> message) {
    final audio = message['a'] == true;
    final muted = message['am'] == true;
    final video = message['v'] == true;
    if (audio != member.audioEnabled || muted != member.audioMuted) {
      member.audioEnabled = audio;
      member.audioMuted = muted;
      _emit(AudioStateChanged(
          roomId: id, participantId: member.id, enabled: audio, muted: muted));
    }
    if (video != member.videoEnabled) {
      member.videoEnabled = video;
      _emit(VideoStateChanged(
          roomId: id, participantId: member.id, enabled: video));
    }
  }

  /// Forgets the remote stream of a connection that is being replaced, so the
  /// application detaches it before the underlying peer connection is
  /// disposed; the new connection announces its own stream.
  void _dropRemoteStream(Member member) {
    member.streams = <String, MediaStream>{};
    if (member.remoteStream == null) return;
    member.remoteStream = null;
    _emit(RemoteStreamChanged(
        roomId: id, participantId: member.id, stream: null));
  }

  void _onRemoteStream(Member member, int generation, MediaStream stream) {
    if (_stale(member, generation)) return;
    member.streams[stream.id] = stream;
    if (screenShare.claimStream(member.id, stream)) return;
    member.remoteStream = stream;
    _emit(RemoteStreamChanged(
        roomId: id, participantId: member.id, stream: stream));
  }

  // ------------------------------------------------------------ host handling

  void _onHostAnnouncement(Member from, Map<String, dynamic> message) {
    final newHost = message['id'];
    if (newHost is! String || !_members.containsKey(newHost)) return;
    final fromHost = from.id == _hostId;
    final oldHostGone = !_members.containsKey(_hostId) ||
        _members[_hostId]?.state == ParticipantConnectionState.failed;
    if (!fromHost && !(oldHostGone && from.id == newHost)) return;
    if (newHost == selfId) {
      _becomeHost();
    } else {
      _setHost(newHost);
    }
  }

  void _setHost(String newHost) {
    if (_hostId == newHost) return;
    _hostId = newHost;
    _isHost = newHost == selfId;
    _emit(HostChanged(roomId: id, hostId: newHost));
  }

  void _becomeHost() {
    var highest = 0;
    for (final member in _members.values) {
      highest = max(highest, member.order);
    }
    _nextOrder = highest + 1;
    _setHost(selfId);
    screenShare.onBecameHost();
    _fire(() async {
      await _broadcastControl(<String, dynamic>{'t': 'host', 'id': selfId});
      await _broadcastRoster();
    }());
  }

  Future<void> _onHostLost() async {
    final oldHost = _hostId;
    final candidates = _members.values
        .where((Member m) =>
            m.id != oldHost &&
            (m.id == selfId ||
                m.state == ParticipantConnectionState.connected))
        .toList()
      ..sort((Member a, Member b) => a.order.compareTo(b.order));
    await _removeMember(oldHost, ParticipantLeaveReason.connectionLost);
    if (!config.hostMigration) {
      _log('host $oldHost lost; host migration is disabled');
      _updateAggregate();
      return;
    }
    final successor = candidates.isEmpty ? selfId : candidates.first.id;
    if (successor == selfId) {
      _becomeHost();
    } else {
      _setHost(successor);
    }
    _updateAggregate();
  }

  Future<void> _closedByHost() async {
    if (_state == RoomState.closed || _state == RoomState.closing) return;
    _state = RoomState.closing;
    await _dispose(emitFinal: false);
    _emit(RoomClosed(roomId: id, closedByHost: true), skipState: true);
    await _events.close();
  }

  Future<void> _removeMember(String peerId, ParticipantLeaveReason reason,
      {bool broadcast = false}) async {
    final member = _members.remove(peerId);
    if (member == null || peerId == selfId) return;
    member.removed = true;
    member.graceTimer?.cancel();
    final waiter = member.connectedWaiter;
    if (waiter != null && !waiter.isCompleted) waiter.complete(false);
    final link = member.link;
    member.link = null;
    _files.peerLost(peerId);
    _lastUnreliable.removeWhere((String key, int _) => key.startsWith('$peerId|'));
    final leaving = member.toInfo(hostId: _hostId, selfId: selfId);
    screenShare.onMemberRemoved(peerId);
    remoteControl.onMemberRemoved(peerId);
    annotations.onMemberRemoved(peerId);
    for (final extension in _extensions.values.toList()) {
      _guardExtension(extension, () => extension.onParticipantLeft(leaving));
    }
    _emit(ParticipantLeft(
        roomId: id, participant: leaving, reason: reason));
    await link?.close();
    if (broadcast && _isHost) _fire(_broadcastRoster());
    _updateAggregate();
  }

  // --------------------------------------------------------------------- data

  /// Sends [data] to every connected participant, or only to [to].
  ///
  /// [data] may be a JSON-encodable value, a [String] or a [Uint8List].
  /// Reliable messages are ordered, chunked when large and wait for channel
  /// capacity. Unreliable messages are dropped when the channel is congested
  /// (see [SendReport.dropped]). [topic] is an application-defined label of at
  /// most 255 UTF-8 bytes that the package never interprets.
  Future<SendReport> sendData(
    Object? data, {
    DataReliability reliability = DataReliability.reliable,
    String? to,
    String topic = '',
  }) async {
    if (topic.startsWith(reservedTopicPrefix)) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'topics starting with "p2p." are reserved for the package');
    }
    return _sendTopic(data, reliability: reliability, to: to, topic: topic);
  }

  Future<SendReport> _sendTopic(
    Object? data, {
    required DataReliability reliability,
    required String? to,
    required String topic,
  }) async {
    _ensureOpen();
    final kind = data is Uint8List
        ? DataKind.binary
        : data is String
            ? DataKind.text
            : DataKind.json;
    final Uint8List payload;
    switch (kind) {
      case DataKind.binary:
        payload = data! as Uint8List;
      case DataKind.text:
        payload = Uint8List.fromList(utf8.encode(data! as String));
      case DataKind.json:
        try {
          payload = Uint8List.fromList(utf8.encode(jsonEncode(data)));
        } on JsonUnsupportedObjectError catch (error) {
          throw P2PException(P2PErrorCode.invalidConfiguration,
              'Data is not JSON-encodable',
              cause: error);
        }
    }
    final limit = reliability == DataReliability.reliable
        ? config.data.maxMessageSize
        : config.data.maxUnreliableMessageSize;
    if (payload.length > limit) {
      throw P2PException(P2PErrorCode.messageTooLarge,
          'Payload of ${payload.length} bytes exceeds the limit of $limit');
    }
    if (utf8.encode(topic).length > FrameCodec.maxTopicBytes) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'topic exceeds 255 bytes');
    }
    final targets = <Member>[];
    if (to != null) {
      final member = _members[to];
      if (member == null || member.id == selfId) {
        throw P2PException(
            P2PErrorCode.invalidConfiguration, 'Unknown participant',
            peerId: to);
      }
      targets.add(member);
    } else {
      targets.addAll(_members.values.where((Member m) =>
          m.id != selfId && m.link?.status == LinkStatus.connected));
    }
    final delivered = <String>[];
    final dropped = <String>[];
    final failed = <String, Object>{};
    await Future.wait<void>(targets.map((Member member) async {
      final link = member.link;
      if (link == null || link.status != LinkStatus.connected) {
        failed[member.id] = P2PException(
            P2PErrorCode.dataChannelClosed, 'Participant is not connected',
            peerId: member.id);
        return;
      }
      try {
        Future<bool> send() => link.sendMessage(
            kind: kind,
            topic: topic,
            payload: payload,
            reliability: reliability);
        final accepted = reliability == DataReliability.reliable
            ? await member.sendLock.run(send)
            : await send();
        (accepted ? delivered : dropped).add(member.id);
      } catch (error) {
        failed[member.id] = error;
      }
    }));
    return SendReport(
        deliveredTo: delivered,
        dropped: dropped,
        failed: failed,
        sizeBytes: payload.length);
  }

  /// Offers a file to [to] and streams [source] once the receiver accepts.
  ///
  /// [source] must produce exactly [size] bytes; it is read lazily, so large
  /// files can come from a file stream without being loaded into memory. The
  /// receiver sees a [FileOffered] event. Transfers are not resumable: a lost
  /// or rebuilt connection fails the transfer, which then has to be repeated.
  Future<FileTransfer> sendFile({
    required String to,
    required String name,
    required int size,
    required Stream<List<int>> source,
    String? mimeType,
    Map<String, dynamic>? metadata,
  }) async {
    _ensureOpen();
    final member = _members[to];
    if (member == null || member.id == selfId) {
      throw P2PException(
          P2PErrorCode.invalidConfiguration, 'Unknown participant',
          peerId: to);
    }
    return _files.send(
      peerId: to,
      name: name,
      size: size,
      source: source,
      mimeType: mimeType,
      metadata: metadata,
    );
  }

  /// Offers an in-memory file; see [sendFile].
  Future<FileTransfer> sendFileBytes({
    required String to,
    required String name,
    required Uint8List bytes,
    String? mimeType,
    Map<String, dynamic>? metadata,
  }) async =>
      sendFile(
        to: to,
        name: name,
        size: bytes.length,
        source: Stream<List<int>>.value(bytes),
        mimeType: mimeType,
        metadata: metadata,
      );

  /// File transfers that have not finished.
  List<FileTransfer> get activeTransfers => _files.active;

  void _onReserved(Member member, DataFrame frame, DataReliability how) {
    final topic = frame.topic;
    final reliable = how == DataReliability.reliable;
    if (topic == fileControlTopic || topic == fileDataTopic) {
      if (reliable) {
        _files.handleFrame(member.id, topic, frame.kind, frame.payload);
      }
      return;
    }
    if (topic.startsWith(extensionTopicPrefix)) {
      _onExtensionFrame(member, frame, how);
      return;
    }
    if (frame.kind != DataKind.json) return;
    Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(utf8.decode(frame.payload));
      if (decoded is! Map) return;
      body = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return;
    }
    switch (topic) {
      case screenTopic:
        if (reliable) screenShare.handle(member.id, body);
      case controlTopic:
        if (reliable) remoteControl.handle(member.id, body);
      case controlMoveTopic:
        if (!reliable && body['t'] == 'in') {
          remoteControl.handle(member.id, body);
        }
      case annotationTopic:
        if (reliable) annotations.handle(member.id, body);
      case laserTopic:
        if (!reliable) annotations.handle(member.id, body);
    }
  }

  void _onExtensionFrame(Member member, DataFrame frame, DataReliability how) {
    final rest = frame.topic.substring(extensionTopicPrefix.length);
    final dot = rest.indexOf('.');
    final extensionId = dot < 0 ? rest : rest.substring(0, dot);
    final extension = _extensions[extensionId];
    if (extension == null) return;
    final subTopic = dot < 0 ? '' : rest.substring(dot + 1);
    final Object? decoded;
    try {
      switch (frame.kind) {
        case DataKind.binary:
          decoded = frame.payload;
        case DataKind.text:
          decoded = utf8.decode(frame.payload);
        case DataKind.json:
          decoded = jsonDecode(utf8.decode(frame.payload));
      }
    } catch (_) {
      return;
    }
    _guardExtension(
        extension,
        () => extension.onMessage(ExtensionMessage(
              senderId: member.id,
              topic: subTopic,
              data: decoded,
              kind: frame.kind,
              reliability: how,
            )));
  }

  void _guardExtension(RoomExtension extension, void Function() action) {
    try {
      action();
    } catch (error) {
      _log('extension ${extension.id} failed: $error');
      _emitError(P2PException(P2PErrorCode.protocolViolation,
          'Extension ${extension.id} threw', cause: error));
    }
  }

  void _onFrame(
      Member member, int generation, DataFrame frame, DataReliability how) {
    if (_stale(member, generation)) return;
    if (frame.topic.startsWith(reservedTopicPrefix)) {
      _onReserved(member, frame, how);
      return;
    }
    if (how == DataReliability.unreliable && config.data.dropStaleUnreliable) {
      final key = '${member.id}|${frame.topic}';
      final last = _lastUnreliable[key];
      if (last != null && !isNewerSequence(frame.sequence, last)) return;
      _lastUnreliable[key] = frame.sequence;
    }
    final Object? decoded;
    try {
      switch (frame.kind) {
        case DataKind.binary:
          decoded = frame.payload;
        case DataKind.text:
          decoded = utf8.decode(frame.payload);
        case DataKind.json:
          decoded = jsonDecode(utf8.decode(frame.payload));
      }
    } catch (error) {
      _emit(ConnectionError(
          roomId: id,
          participantId: member.id,
          error: P2PException(
              P2PErrorCode.protocolViolation, 'Undecodable payload',
              cause: error, peerId: member.id)));
      return;
    }
    _emit(DataReceived(
      roomId: id,
      message: DataMessage(
        senderId: member.id,
        data: decoded,
        kind: frame.kind,
        reliability: how,
        topic: frame.topic,
        sequence: frame.sequence,
        sizeBytes: frame.payload.length,
        receivedAt: DateTime.now(),
      ),
    ));
  }

  // -------------------------------------------------------------------- media

  /// Starts the microphone and publishes it to every participant.
  Future<void> enableAudio({String? deviceId}) async {
    _ensureOpenOrJoining();
    final track = await _media.startAudio(deviceId: deviceId);
    _self.audioEnabled = true;
    _self.audioMuted = _media.audioMuted;
    await _publishTrackToAll(track);
    await _announceMedia();
    _emit(AudioStateChanged(
        roomId: id,
        participantId: selfId,
        enabled: true,
        muted: _media.audioMuted));
  }

  /// Stops the microphone and stops publishing audio.
  Future<void> disableAudio() async {
    if (!_media.audioEnabled) return;
    await _media.stopAudio();
    _self.audioEnabled = false;
    _self.audioMuted = false;
    await _unpublishFromAll('audio');
    await _announceMedia();
    _emit(AudioStateChanged(
        roomId: id, participantId: selfId, enabled: false, muted: false));
  }

  /// Mutes or unmutes the published microphone without renegotiation.
  Future<void> muteAudio(bool muted) async {
    _ensureOpenOrJoining();
    _media.setAudioMuted(muted);
    _self.audioMuted = muted;
    await _announceMedia();
    _emit(AudioStateChanged(
        roomId: id,
        participantId: selfId,
        enabled: _media.audioEnabled,
        muted: muted));
  }

  /// Starts the camera and publishes it to every participant.
  Future<void> enableVideo({VideoConfig? config}) async {
    _ensureOpenOrJoining();
    final track = await _media.startVideo(config: config);
    _self.videoEnabled = true;
    await _publishTrackToAll(track);
    await _announceMedia();
    _emit(VideoStateChanged(roomId: id, participantId: selfId, enabled: true));
  }

  /// Stops the camera and stops publishing video.
  Future<void> disableVideo() async {
    if (!_media.videoEnabled) return;
    await _media.stopVideo();
    _self.videoEnabled = false;
    await _unpublishFromAll('video');
    await _announceMedia();
    _emit(VideoStateChanged(roomId: id, participantId: selfId, enabled: false));
  }

  /// Switches camera (front/rear on mobile, next device on desktop).
  Future<void> switchCamera() async {
    final replaced = await _media.switchCamera();
    if (replaced != null) await _publishTrackToAll(replaced);
  }

  /// Applies new capture and encoder settings to the running camera.
  Future<void> applyVideoConfig(VideoConfig newConfig) async {
    if (!_media.videoEnabled) {
      throw const P2PException(
          P2PErrorCode.mediaFailure, 'The camera is not running');
    }
    final track = await _media.replaceVideo(newConfig);
    await _publishTrackToAll(track);
  }

  /// Captures the camera again with the current settings and swaps the new
  /// track in without renegotiation.
  ///
  /// Use it when the platform took the camera away, typically while a
  /// mobile app was in the background: the old track stays "live" but
  /// delivers no frames any more.
  Future<void> restartVideo() async {
    _ensureOpenOrJoining();
    if (!_media.videoEnabled) return;
    final track = await _media.replaceVideo(_media.videoConfig);
    await _publishTrackToAll(track);
  }

  /// Switches the capture device of the running camera.
  Future<void> selectVideoInput(String deviceId) =>
      applyVideoConfig(_media.videoConfig.copyWith(deviceId: deviceId));

  /// Routes microphone capture to [deviceId].
  Future<void> selectAudioInput(String deviceId) async {
    final replaced = await _media.selectAudioInput(deviceId);
    if (replaced != null) await _publishTrackToAll(replaced);
  }

  /// Routes playback to [deviceId] on Android, macOS and Windows.
  Future<void> selectAudioOutput(String deviceId) =>
      _media.selectAudioOutput(deviceId);

  /// Chooses loudspeaker or earpiece on Android and iOS.
  Future<void> setSpeakerphone(bool enabled) => _media.setSpeakerphone(enabled);

  /// Lists audio and video devices.
  Future<List<MediaDeviceInfo>> devices() => _media.devices();

  /// Publishes [track] on every link. Only a link that needed a new sender
  /// renegotiates; swapping the track of an existing sender does not.
  Future<void> _publishTrackToAll(MediaStreamTrack track) async {
    final stream = _media.stream;
    if (stream == null) return;
    for (final member in _members.values.toList()) {
      final link = member.link;
      if (member.id == selfId || link == null) continue;
      try {
        final added = await link.setLocalTrack(
            track, stream, _media.videoConfig.maxBitrateKbps);
        if (added) {
          unawaited(link.requestNegotiation().catchError(
              (Object error) => _emitError(error, peerId: member.id)));
        }
      } catch (error) {
        _emitError(error, peerId: member.id);
      }
    }
  }

  Future<void> _unpublishFromAll(String kind) async {
    for (final member in _members.values.toList()) {
      final link = member.link;
      if (member.id == selfId || link == null) continue;
      try {
        if (await link.clearLocalTrack(kind)) {
          unawaited(link.requestNegotiation().catchError(
              (Object error) => _emitError(error, peerId: member.id)));
        }
      } catch (error) {
        _emitError(error, peerId: member.id);
      }
    }
  }

  Future<void> _publishTracksTo(PeerChannel link, {required bool negotiate}) async {
    final stream = _media.stream;
    if (stream == null) return;
    for (final track in <MediaStreamTrack?>[
      _media.audioTrack,
      _media.videoTrack
    ]) {
      if (track == null) continue;
      await link.setLocalTrack(
          track, stream, _media.videoConfig.maxBitrateKbps);
    }
    final capture = _screenPublished;
    final options = _screenOptions;
    if (capture != null && options != null) {
      await _publishScreenTo(link, capture, options);
    }
    if (negotiate) await link.requestNegotiation();
  }

  Future<void> _publishScreenTo(PeerChannel link, MediaScreenCapture capture,
      ScreenCaptureOptions options) async {
    await link.setLocalTrack(capture.video, capture.stream, options.maxBitrateKbps,
        slot: 'screen',
        degradation: options.contentHint == ScreenContentHint.motion
            ? RTCDegradationPreference.MAINTAIN_FRAMERATE
            : RTCDegradationPreference.MAINTAIN_RESOLUTION,
        maxFramerate: options.frameRate);
    final audio = capture.audio;
    if (audio != null) {
      await link.setLocalTrack(audio, capture.stream, null, slot: 'screenAudio');
    }
  }

  Future<void> _publishScreen(
      MediaScreenCapture capture, ScreenCaptureOptions options) async {
    _screenPublished = capture;
    _screenOptions = options;
    for (final member in _members.values.toList()) {
      final link = member.link;
      if (member.id == selfId || link == null) continue;
      try {
        await _publishScreenTo(link, capture, options);
        unawaited(link.requestNegotiation().catchError(
            (Object error) => _emitError(error, peerId: member.id)));
      } catch (error) {
        _emitError(error, peerId: member.id);
      }
    }
  }

  Future<void> _unpublishScreen(MediaScreenCapture capture) async {
    if (identical(_screenPublished, capture)) {
      _screenPublished = null;
      _screenOptions = null;
    }
    for (final member in _members.values.toList()) {
      final link = member.link;
      if (member.id == selfId || link == null) continue;
      try {
        final video = await link.clearLocalTrack('screen');
        final audio = await link.clearLocalTrack('screenAudio');
        if (video || audio) await link.requestNegotiation();
      } catch (error) {
        _emitError(error, peerId: member.id);
      }
    }
    await _media.stopScreenCapture(capture);
  }

  void _onShareEnded(String sharerId) {
    remoteControl.onShareEnded(sharerId);
    annotations.onShareEnded(sharerId);
  }

  // --------------------------------------------------------------- extensions

  /// Adds an application-defined feature to the room.
  ///
  /// Throws if the id is invalid or already registered. Every participant
  /// that should take part must register an extension with the same id.
  void registerExtension(RoomExtension extension) {
    _ensureOpenOrJoining();
    final extensionId = extension.id;
    if (!isValidExtensionId(extensionId)) {
      throw P2PException(P2PErrorCode.invalidConfiguration,
          'Invalid extension id "$extensionId"');
    }
    if (_extensions.containsKey(extensionId)) {
      throw P2PException(P2PErrorCode.invalidConfiguration,
          'Extension "$extensionId" is already registered');
    }
    _extensions[extensionId] = extension;
    try {
      extension.attach(_ExtensionContextImpl(this, extensionId));
    } catch (error) {
      _extensions.remove(extensionId);
      throw P2PException(P2PErrorCode.invalidConfiguration,
          'Extension "$extensionId" failed to attach',
          cause: error);
    }
  }

  /// Removes an extension and calls its `detach`.
  void unregisterExtension(String extensionId) {
    final extension = _extensions.remove(extensionId);
    if (extension != null) _guardExtension(extension, extension.detach);
  }

  /// The registered extension of type [T], if any.
  T? extension<T extends RoomExtension>() {
    for (final extension in _extensions.values) {
      if (extension is T) return extension;
    }
    return null;
  }

  /// Registered extensions.
  List<RoomExtension> get extensions =>
      List<RoomExtension>.unmodifiable(_extensions.values);

  /// Requests waiting for the host's decision (host only).
  List<String> get pendingJoinRequests =>
      List<String>.unmodifiable(_pendingJoins.keys);

  /// Host: approves a waiting join request by participant id.
  Future<void> approveJoin(String participantId) {
    _requireHost();
    return _approveJoin(participantId);
  }

  /// Host: denies a waiting join request by participant id.
  Future<void> denyJoin(String participantId, [String reason = 'denied']) {
    _requireHost();
    return _denyJoin(participantId, reason);
  }

  void _requireHost() {
    if (!_isHost) {
      throw const P2PException(
          P2PErrorCode.hostOnly, 'Only the host can do this');
    }
  }

  Future<void> _announceMedia() => _broadcastControl(_mediaMessage());

  // ---------------------------------------------------------------- lifecycle

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(config.heartbeatInterval, (Timer _) {
      if (_state != RoomState.open) return;
      final now = DateTime.now();
      for (final member in _members.values.toList()) {
        if (member.id == selfId || member.removed) continue;
        final link = member.link;
        if (link != null && link.status == LinkStatus.connected) {
          unawaited(link
              .sendControl(<String, dynamic>{'t': 'ping'})
              .catchError((Object _) {}));
          if (now.difference(link.lastControlActivity) >
              config.heartbeatTimeout) {
            _log('${member.id} timed out');
            _onLinkDown(member);
          }
        } else if (member.state == ParticipantConnectionState.connecting &&
            !member.everConnected &&
            now.difference(member.stateSince) > config.joinTimeout) {
          if (_isHost) {
            _fire(_removeMember(
                member.id, ParticipantLeaveReason.connectionLost,
                broadcast: true));
          } else {
            _onLinkDown(member);
          }
        }
      }
    });
  }

  void _setState(Member member, ParticipantConnectionState next) {
    if (member.state == next) return;
    member.state = next;
    member.stateSince = DateTime.now();
    _emit(ParticipantConnectionChanged(
        roomId: id, participantId: member.id, state: next));
  }

  void _updateAggregate({bool silent = false}) {
    if (_state == RoomState.closed || _state == RoomState.closing) {
      _setAggregate(RoomConnectionState.disconnected, silent: silent);
      return;
    }
    final others = _members.values.where((Member m) => m.id != selfId).toList();
    RoomConnectionState next;
    if (_state == RoomState.connecting) {
      next = RoomConnectionState.connecting;
    } else if (others.any((Member m) =>
        m.state == ParticipantConnectionState.reconnecting)) {
      next = RoomConnectionState.reconnecting;
    } else if (others.isNotEmpty &&
        others.every((Member m) =>
            m.state == ParticipantConnectionState.connecting ||
            m.state == ParticipantConnectionState.idle)) {
      next = RoomConnectionState.connecting;
    } else {
      next = RoomConnectionState.connected;
    }
    _setAggregate(next, silent: silent);
  }

  void _setAggregate(RoomConnectionState next, {bool silent = false}) {
    if (_aggregate == next) return;
    _aggregate = next;
    if (silent) return;
    _emit(ConnectionStateChanged(roomId: id, state: next));
  }

  /// Statistics for every direct connection.
  Future<Map<String, ConnectionStats>> stats() async {
    final result = <String, ConnectionStats>{};
    for (final member in _members.values) {
      final link = member.link;
      if (member.id == selfId || link == null) continue;
      result[member.id] = await link.stats();
    }
    return result;
  }

  /// Leaves the room. A host hands the role to the longest-standing
  /// participant first, so the room continues for everybody else.
  Future<void> leave() async {
    if (_state == RoomState.closed || _state == RoomState.closing) return;
    _state = RoomState.closing;
    if (_isHost) {
      final successor = _members.values
          .where((Member m) =>
              m.id != selfId && m.state == ParticipantConnectionState.connected)
          .toList()
        ..sort((Member a, Member b) => a.order.compareTo(b.order));
      if (successor.isNotEmpty) {
        await _broadcastControl(
            <String, dynamic>{'t': 'host', 'id': successor.first.id});
      }
    }
    await _broadcastControl(<String, dynamic>{'t': 'leave'});
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await _dispose(emitFinal: true);
  }

  /// Ends the room for everybody. Only the host may call this.
  Future<void> close() async {
    if (!_isHost) {
      throw const P2PException(
          P2PErrorCode.hostOnly, 'Only the host can close the room');
    }
    if (_state == RoomState.closed || _state == RoomState.closing) return;
    _state = RoomState.closing;
    try {
      await _broadcastControl(<String, dynamic>{'t': 'close'})
          .timeout(const Duration(milliseconds: 500), onTimeout: () {});
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await _dispose(emitFinal: false);
    _emit(RoomClosed(roomId: id, closedByHost: true), skipState: true);
    await _events.close();
  }

  Future<void> _dispose({required bool emitFinal}) async {
    if (_state == RoomState.closed) return;
    _state = RoomState.closing;
    _heartbeat?.cancel();
    _heartbeat = null;
    try {
      await _mediaSubscription?.cancel()
          .timeout(const Duration(milliseconds: 500), onTimeout: () {});
    } catch (_) {}
    final joined = _joined;
    if (joined != null && !joined.isCompleted) {
      joined.completeError(const P2PException(
          P2PErrorCode.disposed, 'The room was disposed while joining'));
      unawaited(joined.future.catchError((Object _) {}));
    }
    final found = _hostFound;
    if (found != null && !found.isCompleted) {
      found.completeError(const P2PException(
          P2PErrorCode.disposed, 'The room was disposed while joining'));
      unawaited(found.future.catchError((Object _) => ''));
    }
    _files.dispose();
    for (final pending in _pendingJoins.values) {
      pending.timer.cancel();
    }
    _pendingJoins.clear();
    _approvedJoins.clear();
    screenShare.dispose();
    remoteControl.dispose();
    annotations.dispose();
    for (final extension in _extensions.values.toList()) {
      _guardExtension(extension, extension.detach);
    }
    _extensions.clear();
    final members = _members.values.toList();
    for (final member in members) {
      member.removed = true;
      member.graceTimer?.cancel();
      final waiter = member.connectedWaiter;
      if (waiter != null && !waiter.isCompleted) waiter.complete(false);
      try {
        await member.link?.close()
            .timeout(const Duration(seconds: 1), onTimeout: () {});
      } catch (_) {}
      member.link = null;
    }
    try {
      await _media.dispose()
          .timeout(const Duration(seconds: 1), onTimeout: () {});
    } catch (_) {}
    try {
      await _adapterSubscription?.cancel()
          .timeout(const Duration(milliseconds: 500), onTimeout: () {});
    } catch (_) {}
    _adapterSubscription = null;
    try {
      await _adapter.disconnect()
          .timeout(const Duration(seconds: 1), onTimeout: () {});
    } catch (error) {
      _log('adapter disconnect failed: $error');
    }
    _early.clear();
    _lastUnreliable.clear();
    _state = RoomState.closed;
    _updateAggregate();
    _onDisposed(this);
    if (emitFinal) {
      _emit(RoomLeft(roomId: id), skipState: true);
      await _events.close();
    }
  }

  // ---------------------------------------------------------------- utilities

  void _ensureOpen() {
    if (_state != RoomState.open) {
      throw const P2PException(P2PErrorCode.disposed, 'The room is not open');
    }
  }

  void _ensureOpenOrJoining() {
    if (_state == RoomState.closed || _state == RoomState.closing) {
      throw const P2PException(P2PErrorCode.disposed, 'The room is closed');
    }
  }

  void _emit(RoomEvent event, {bool skipState = false}) {
    if (!skipState && _state == RoomState.closed) return;
    _events.add(event);
  }

  void _emitError(Object error, {String? peerId}) {
    _emit(ConnectionError(
      roomId: id,
      participantId: peerId,
      error: error is P2PException
          ? error
          : P2PException(P2PErrorCode.connectionFailed, 'Operation failed',
              cause: error, peerId: peerId),
    ));
  }

  void _fire(Future<void> future, {String? peerId}) {
    unawaited(future.catchError((Object error) {
      _emitError(error, peerId: peerId);
    }));
  }

  void _log(String message) => config.logger?.call('[$id] $message');
}

final class _RoomFileHost implements FileTransferHost {
  _RoomFileHost(this._room);

  final Room _room;

  @override
  Future<bool> sendReliable(
      String peerId, DataKind kind, String topic, Uint8List payload) {
    final member = _room._members[peerId];
    final link = member?.link;
    if (member == null || link == null || link.status != LinkStatus.connected) {
      throw P2PException(
          P2PErrorCode.dataChannelClosed, 'Participant is not connected',
          peerId: peerId);
    }
    return member.sendLock.run(() => link.sendMessage(
        kind: kind,
        topic: topic,
        payload: payload,
        reliability: DataReliability.reliable));
  }

  @override
  void onOffer(FileOffer offer) =>
      _room._emit(FileOffered(roomId: _room.id, offer: offer));

  @override
  void log(String message) => _room._log(message);
}


final class _PendingJoin {
  _PendingJoin(this.signal, this.timer);

  VerifiedSignal signal;
  final Timer timer;
}

/// Bridges the room to the screen, control and annotation services.
final class _RoomServices implements RoomServiceHost, ScreenShareBackend {
  _RoomServices(this._room);

  final Room _room;

  @override
  String get roomId => _room.id;

  @override
  String get selfId => _room.selfId;

  @override
  String get hostId => _room._hostId;

  @override
  bool get isHost => _room._isHost;

  @override
  List<ParticipantInfo> get participants => _room.participants;

  @override
  bool isMember(String id) => _room._members.containsKey(id);

  @override
  Future<void> sendJson(String topic, Map<String, dynamic> body,
      {String? to, bool reliable = true}) async {
    if (_room._state == RoomState.closing || _room._state == RoomState.closed) {
      return;
    }
    if (to != null && !_room._members.containsKey(to)) return;
    await _room._sendTopic(body,
        reliability:
            reliable ? DataReliability.reliable : DataReliability.unreliable,
        to: to,
        topic: topic);
  }

  @override
  void emit(RoomEvent event) => _room._emit(event);

  @override
  MediaStream? findRemoteStream(String participantId, String streamId) =>
      _room._members[participantId]?.streams[streamId];

  @override
  void reclaimRemoteStream(String participantId, String streamId) {
    final member = _room._members[participantId];
    if (member == null || member.remoteStream?.id != streamId) return;
    final others = member.streams.values
        .where((MediaStream s) => s.id != streamId)
        .toList();
    member.remoteStream = others.isEmpty ? null : others.first;
    _room._emit(RemoteStreamChanged(
        roomId: _room.id,
        participantId: participantId,
        stream: member.remoteStream));
  }

  @override
  void log(String message) => _room._log(message);

  @override
  Future<ScreenCapture> capture(ScreenCaptureOptions options) =>
      _room._media.startScreenCapture(options);

  @override
  Future<void> publish(ScreenCapture capture, ScreenCaptureOptions options) =>
      _room._publishScreen(capture as MediaScreenCapture, options);

  @override
  Future<void> unpublish(ScreenCapture capture) =>
      _room._unpublishScreen(capture as MediaScreenCapture);

  @override
  void setPaused(ScreenCapture capture, bool paused) {
    (capture as MediaScreenCapture).video.enabled = !paused;
  }
}

final class _ExtensionContextImpl implements ExtensionContext {
  _ExtensionContextImpl(this._room, this._extensionId);

  final Room _room;
  final String _extensionId;

  @override
  String get roomId => _room.id;

  @override
  String get selfId => _room.selfId;

  @override
  String get hostId => _room._hostId;

  @override
  bool get isHost => _room._isHost;

  @override
  List<ParticipantInfo> get participants => _room.participants;

  @override
  Future<SendReport> send(
    String topic,
    Object? data, {
    String? to,
    DataReliability reliability = DataReliability.reliable,
  }) {
    final clean = topic.isEmpty ? '' : '.$topic';
    return _room._sendTopic(data,
        reliability: reliability,
        to: to,
        topic: '$extensionTopicPrefix$_extensionId$clean');
  }

  @override
  void emit(Object payload) => _room._emit(ExtensionEvent(
      roomId: _room.id, extensionId: _extensionId, payload: payload));

  @override
  void log(String message) => _room._log('[$_extensionId] $message');
}
