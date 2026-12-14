import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../api/p2p_rooms.dart';
import '../errors/p2p_exception.dart';
import '../events/room_events.dart';
import '../models/enums.dart';
import '../models/participant_info.dart';
import '../room/room.dart';
import '../services/room_extension.dart';
import '../services/screen_sources.dart';
import '../services/share_models.dart';
import 'meeting_chat_extension.dart';
import 'meeting_models.dart';
import 'network_monitor.dart';

/// Builds the application's own room extensions (a shared whiteboard, a
/// Quran board, a quiz, ...). Called for every room the meeting enters,
/// including after an automatic rejoin, so keep the feature state outside
/// the extension and let the extension only carry messages.
typedef MeetingExtensionsBuilder = List<RoomExtension> Function(Room room);

/// Picks the screen or window to share on desktop; null shares the first
/// source (or opens the system picker where there is one).
typedef MeetingScreenSourcePicker = Future<String?> Function(
    List<ScreenSource> sources);

/// Owns one live meeting: connection and automatic recovery, media, screen
/// sharing, the built-in chat and the video renderers.
///
/// It is the model behind `MeetingRoomView`, and can also drive a fully
/// custom interface: every action is a method and every piece of state a
/// getter; listen to it as a [ChangeNotifier].
///
/// Recovery is built in: network changes (Wi-Fi to mobile data, another
/// access point) restart the connections at once, a guest that stays cut
/// off from the host rejoins by itself while the meeting stays on screen,
/// and the camera is captured again when a mobile app returns from the
/// background.
class MeetingRoomController extends ChangeNotifier with WidgetsBindingObserver {
  /// Creates a controller. Nothing happens until [join].
  ///
  /// [expectHost] tells whether this participant creates the room (the
  /// teacher); guests wait and retry while the host is not there yet.
  MeetingRoomController({
    required this.connector,
    required this.expectHost,
    this.extensions,
    this.chatExtensionId = 'p2p_meeting_chat',
    this.onScreenShareStarting,
    this.onScreenShareStopped,
    this.screenSourcePicker,
    this.hostLossTolerance = const Duration(seconds: 25),
    this.maxLogLines = 250,
  });

  /// Connects to the room; see [NostrMeetingConnector] for a ready one.
  final MeetingConnector connector;

  /// Whether this participant creates the room.
  final bool expectHost;

  /// Application extensions registered on every room the meeting enters.
  final MeetingExtensionsBuilder? extensions;

  /// Extension id of the built-in chat. Every participant must use the same.
  final String chatExtensionId;

  /// Called before a local screen share starts (for example to start an
  /// Android foreground service, which media projection requires).
  final Future<void> Function()? onScreenShareStarting;

  /// Called after the local screen share stopped.
  final Future<void> Function()? onScreenShareStopped;

  /// Chooses the desktop screen source to share.
  final MeetingScreenSourcePicker? screenSourcePicker;

  /// A guest whose link to the host stays down this long rejoins.
  final Duration hostLossTolerance;

  /// Lines kept in [logs].
  final int maxLogLines;

  // ------------------------------------------------------------------ state

  P2PRooms? _p2p;
  Room? _room;
  MeetingChatExtension? _chat;
  StreamSubscription<RoomEvent>? _eventsSub;
  StreamSubscription<void>? _deviceChangesSub;

  /// Local camera preview.
  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final Map<String, RTCVideoRenderer> _cameraRenderers = {};
  final Map<String, RTCVideoRenderer> _screenRenderers = {};
  final Map<String, Future<RTCVideoRenderer>> _pendingRenderers = {};
  final List<MeetingChatEntry> _chatMessages = [];
  final List<String> _logs = [];
  final StreamController<MeetingNotice> _notices =
      StreamController<MeetingNotice>.broadcast();

  MeetingPhase _phase = MeetingPhase.idle;
  String? _errorMessage;
  int _waitAttempt = 0;
  bool _audioMuted = false;
  int _unreadChatCount = 0;
  bool _isChatOpen = false;
  bool _disposed = false;
  bool _ending = false;
  bool _localRendererInitialized = false;
  Timer? _waitRetryTimer;

  MeetingFocus? _focus;
  List<MediaDeviceInfo> _devices = const [];
  String? _selectedMicId;
  String? _selectedSpeakerId;
  String? _selectedCameraId;

  // Last known room snapshot, kept while the room is being rejoined.
  List<ParticipantInfo> _participants = const [];
  List<ScreenShareInfo> _activeShares = const [];
  RoomConnectionState _connectionState = RoomConnectionState.connecting;
  bool _audioEnabled = false;
  bool _videoEnabled = false;
  bool _isScreenSharing = false;
  bool _isHost = false;
  String? _selfId;

  String _displayName = '';
  bool _initialAudio = true;
  bool _initialVideo = false;

  final String _clientId = _randomClientId();
  final NetworkMonitor _network = NetworkMonitor();
  StreamSubscription<NetworkChange>? _networkSub;
  Timer? _healthTimer;
  bool _lifecycleObserved = false;
  bool _wasInBackground = false;
  bool _rejoining = false;
  bool _hostLost = false;
  DateTime? _hostTroubleSince;
  DateTime _lastCameraRestart = DateTime.fromMillisecondsSinceEpoch(0);

  /// Lifecycle phase.
  MeetingPhase get phase => _phase;

  /// Why joining failed, when [phase] is [MeetingPhase.failed].
  String? get errorMessage => _errorMessage;

  /// Automatic retries so far while waiting for the host.
  int get waitAttempt => _waitAttempt;

  /// Whether the meeting is over for this participant.
  bool get isEnded => _phase == MeetingPhase.ended;

  /// Whether the room is being rejoined after the connection was lost.
  bool get isRejoining => _rejoining;

  /// The current room; null while connecting or rejoining.
  Room? get room => _room;

  /// Local participant id in the current room.
  String? get selfId => _selfId;

  /// Whether the local participant is the host of the room.
  bool get isHost => _isHost;

  /// Everybody in the room, the local participant included.
  List<ParticipantInfo> get participants => _participants;

  /// Running screen shares (local and remote).
  List<ScreenShareInfo> get activeShares => _activeShares;

  /// Aggregate connection state; `reconnecting` while rejoining.
  RoomConnectionState get connectionState => _connectionState;

  /// Whether a microphone is published.
  bool get audioEnabled => _audioEnabled;

  /// Whether the published microphone is muted.
  bool get audioMuted => _audioMuted;

  /// Whether the microphone is off for the others (missing or muted).
  bool get micOff => !_audioEnabled || _audioMuted;

  /// Whether the camera is published.
  bool get videoEnabled => _videoEnabled;

  /// Whether this participant shares its screen.
  bool get isScreenSharing => _isScreenSharing;

  /// Built-in chat history.
  List<MeetingChatEntry> get chatMessages =>
      List<MeetingChatEntry>.unmodifiable(_chatMessages);

  /// Chat messages received while the chat was closed.
  int get unreadChatCount => _unreadChatCount;

  /// What the stage shows, if the user picked something.
  MeetingFocus? get focus => _focus;

  /// Media devices known at the last [refreshDevices].
  List<MediaDeviceInfo> get devices => _devices;

  /// Chosen microphone (null: system default).
  String? get selectedMicId => _selectedMicId;

  /// Chosen speaker (null: system default).
  String? get selectedSpeakerId => _selectedSpeakerId;

  /// Chosen camera (null: system default).
  String? get selectedCameraId => _selectedCameraId;

  /// Connection log, newest first.
  List<String> get logs => List<String>.unmodifiable(_logs);

  /// Problems the user should know about (camera failed, ...).
  Stream<MeetingNotice> get notices => _notices.stream;

  /// Renderer of a participant's camera (the local preview for self).
  RTCVideoRenderer? cameraRendererOf(String participantId) =>
      participantId == _selfId ? localRenderer : _cameraRenderers[participantId];

  /// Renderer of a participant's screen share, once it has a stream.
  RTCVideoRenderer? screenRendererOf(String participantId) =>
      _screenRenderers[participantId];

  /// Adds a line to the connection log.
  void addLog(String message) {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final line = '[${two(now.hour)}:${two(now.minute)}:${two(now.second)}] '
        '$message';
    debugPrint('[Meeting] $line');
    _logs.insert(0, line);
    if (_logs.length > maxLogLines) _logs.removeLast();
  }

  /// Empties the connection log.
  void clearLogs() {
    _logs.clear();
    if (!_disposed) notifyListeners();
  }

  void _notice(MeetingNoticeKind kind, [Object? detail]) {
    if (detail != null) addLog('Notice ${kind.name}: $detail');
    if (!_notices.isClosed) {
      _notices.add(MeetingNotice(kind, detail?.toString()));
    }
  }

  // -------------------------------------------------------------------- join

  /// Creates (host) or joins (guest) the room.
  Future<void> join({
    required String displayName,
    bool audioEnabled = true,
    bool videoEnabled = false,
  }) async {
    if (_disposed || _ending) return;
    _displayName = displayName;
    _initialAudio = audioEnabled;
    _initialVideo = videoEnabled;
    _waitRetryTimer?.cancel();
    if (_waitAttempt == 0) {
      _phase = MeetingPhase.connecting;
      notifyListeners();
    }
    _startWatchers();
    try {
      if (!_localRendererInitialized) {
        await localRenderer.initialize();
        _localRendererInitialized = true;
      }
      addLog('Connecting (${expectHost ? "HOST" : "GUEST"})');
      final result = await _connect(
        audioEnabled: audioEnabled,
        videoEnabled: videoEnabled,
        joinTimeout: expectHost
            ? const Duration(seconds: 45)
            : const Duration(seconds: 20),
        isRejoin: false,
      );
      if (_disposed || _ending) {
        await result.p2p.dispose();
        return;
      }
      _waitAttempt = 0;
      await _attachRoom(result);
    } on P2PException catch (e) {
      if (_disposed || _ending) return;
      addLog('P2PException(${e.code.name}): ${e.message}'
          '${e.cause != null ? " | cause=${e.cause}" : ""}');
      final waiting = !expectHost &&
          (e.code == P2PErrorCode.joinTimeout ||
              e.code == P2PErrorCode.signalingFailure ||
              e.code == P2PErrorCode.connectionFailed);
      if (waiting) {
        _scheduleAutoRetry();
      } else {
        _fail(e.message);
      }
    } catch (e) {
      if (_disposed || _ending) return;
      addLog('Error: $e');
      if (!expectHost) {
        _scheduleAutoRetry();
      } else {
        _fail(e.toString());
      }
    }
  }

  /// Joins again with the settings of the last [join] (after a failure).
  Future<void> retry() {
    _waitAttempt = 0;
    return join(
      displayName: _displayName,
      audioEnabled: _initialAudio,
      videoEnabled: _initialVideo,
    );
  }

  Future<MeetingConnection> _connect({
    required bool audioEnabled,
    required bool videoEnabled,
    required Duration joinTimeout,
    required bool isRejoin,
  }) {
    return connector(MeetingJoinRequest(
      displayName: _displayName,
      audioEnabled: audioEnabled,
      videoEnabled: videoEnabled,
      clientId: _clientId,
      joinTimeout: joinTimeout,
      isRejoin: isRejoin,
      logger: (msg) => addLog('[P2P] $msg'),
    ));
  }

  void _fail(String message) {
    _waitAttempt = 0;
    _errorMessage = message;
    _phase = MeetingPhase.failed;
    notifyListeners();
  }

  void _scheduleAutoRetry() {
    _waitAttempt++;
    _phase = MeetingPhase.waitingForHost;
    notifyListeners();
    _waitRetryTimer?.cancel();
    _waitRetryTimer = Timer(const Duration(seconds: 4), () {
      if (_disposed || _ending) return;
      unawaited(join(
        displayName: _displayName,
        audioEnabled: _initialAudio,
        videoEnabled: _initialVideo,
      ));
    });
  }

  Future<void> _attachRoom(MeetingConnection result) async {
    final room = result.room;
    _p2p = result.p2p;
    _room = room;
    _selfId = room.selfId;
    _hostLost = false;
    _hostTroubleSince = null;
    _audioMuted = room.audioMuted;
    if (_isMobile) {
      try {
        await room.setSpeakerphone(true);
      } catch (_) {}
    }
    _syncLocalRenderer();

    _chat = MeetingChatExtension(
      id: chatExtensionId,
      selfId: room.selfId,
      onIncomingMessage: _onIncomingChatMessage,
    );
    room.registerExtension(_chat!);
    for (final extension in extensions?.call(room) ?? const <RoomExtension>[]) {
      room.registerExtension(extension);
    }

    _eventsSub = room.events.listen(
      (event) => _onRoomEvent(room, event),
      onDone: () {
        if (!_disposed &&
            !_rejoining &&
            identical(_room, room) &&
            _phase != MeetingPhase.ended) {
          _phase = MeetingPhase.ended;
          notifyListeners();
        }
      },
    );
    _deviceChangesSub = room.deviceChanges.listen((_) {
      unawaited(refreshDevices());
    });

    // Catch up with shares that started before we subscribed.
    for (final info in room.screenShare.active) {
      if (info.participantId == room.selfId) continue;
      final stream = room.screenShare.streamFor(info.participantId);
      if (stream != null) await _setScreenRenderer(info.participantId, stream);
    }
    unawaited(refreshDevices());
    addLog('Connected: selfId=${room.selfId}, hostId=${room.hostId}');
    _emit();
  }

  // -------------------------------------------------- connection resilience

  static bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  void _startWatchers() {
    if (!_lifecycleObserved) {
      _lifecycleObserved = true;
      WidgetsBinding.instance.addObserver(this);
    }
    _networkSub ??= _network.changes.listen(_onNetworkChange);
    _network.start();
    _healthTimer ??= Timer.periodic(
      const Duration(seconds: 2),
      (_) => _checkHostHealth(),
    );
  }

  void _onNetworkChange(NetworkChange change) {
    if (_disposed || _ending) return;
    addLog('Network ${change.name}');
    if (change == NetworkChange.lost) return;
    final room = _room;
    if (room == null || _rejoining) return;
    // New addresses mean the old ICE path and relay sockets are dead.
    unawaited(room.reconnect().catchError((Object e) {
      addLog('Reconnect failed: $e');
    }));
  }

  void _checkHostHealth() {
    final room = _room;
    if (room == null || expectHost || _rejoining || _ending || _disposed) {
      return;
    }
    if (_hostLost) {
      unawaited(_rejoin('the host connection was lost'));
      return;
    }
    if (room.isHost) {
      // The host handed the role over on purpose (Room.leave).
      _hostTroubleSince = null;
      return;
    }
    final host = room.participants
        .where((p) => p.id == room.hostId && !p.isSelf)
        .firstOrNull;
    if (host != null &&
        host.connectionState == ParticipantConnectionState.connected) {
      _hostTroubleSince = null;
      return;
    }
    if (_network.isOffline) return;
    final since = _hostTroubleSince ??= DateTime.now();
    if (DateTime.now().difference(since) > hostLossTolerance) {
      unawaited(_rejoin(
          'no connection to the host for ${hostLossTolerance.inSeconds}s'));
    }
  }

  Future<void> _rejoin(String reason) async {
    if (_rejoining || _disposed || _ending) return;
    final oldRoom = _room;
    if (oldRoom == null) return;
    _rejoining = true;
    addLog('Rejoining: $reason');
    final wantAudio = oldRoom.audioEnabled;
    final wantVideo = oldRoom.videoEnabled;
    final wasMuted = _audioMuted;
    await _detachRoom();
    _connectionState = RoomConnectionState.reconnecting;
    if (!_disposed) notifyListeners();

    var attempt = 0;
    while (!_disposed && !_ending) {
      attempt++;
      try {
        final result = await _connect(
          audioEnabled: wantAudio,
          videoEnabled: wantVideo,
          joinTimeout: const Duration(seconds: 20),
          isRejoin: true,
        );
        if (_disposed || _ending) {
          await result.p2p.dispose();
          break;
        }
        if (wasMuted && result.room.audioEnabled) {
          try {
            await result.room.muteAudio(true);
          } catch (_) {}
        }
        try {
          await _attachRoom(result);
        } catch (_) {
          await _detachRoom();
          rethrow;
        }
        _rejoining = false;
        addLog('Rejoined after $attempt attempt(s)');
        if (!_disposed) notifyListeners();
        return;
      } catch (e) {
        addLog('Rejoin attempt $attempt failed: $e');
        await Future<void>.delayed(Duration(seconds: min(2 * attempt, 8)));
      }
    }
    _rejoining = false;
  }

  /// Releases the current room but keeps the chat and the local renderer.
  Future<void> _detachRoom() async {
    final room = _room;
    final p2p = _p2p;
    _room = null;
    _p2p = null;
    _chat = null;
    await _eventsSub?.cancel();
    _eventsSub = null;
    await _deviceChangesSub?.cancel();
    _deviceChangesSub = null;
    if (_localRendererInitialized) localRenderer.srcObject = null;
    await _disposeRenderers();
    _focus = null;
    try {
      await (room?.leave() ?? Future<void>.value())
          .timeout(const Duration(seconds: 3), onTimeout: () {});
    } catch (_) {}
    try {
      await (p2p?.dispose() ?? Future<void>.value())
          .timeout(const Duration(seconds: 2), onTimeout: () {});
    } catch (_) {}
  }

  Future<void> _disposeRenderers() async {
    for (final renderer in [
      ..._cameraRenderers.values,
      ..._screenRenderers.values,
    ]) {
      try {
        renderer.srcObject = null;
        await renderer.dispose();
      } catch (_) {}
    }
    _cameraRenderers.clear();
    _screenRenderers.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _wasInBackground = true;
      return;
    }
    if (state != AppLifecycleState.resumed || !_wasInBackground) return;
    _wasInBackground = false;
    unawaited(_network.checkNow());
    if (_isMobile) {
      // Android and iOS take the camera away from a background app.
      unawaited(_restartCamera('the app returned to the foreground'));
    }
  }

  Future<void> _restartCamera(String reason) async {
    final room = _room;
    if (room == null || !room.videoEnabled || _rejoining) return;
    final now = DateTime.now();
    if (now.difference(_lastCameraRestart) < const Duration(seconds: 3)) return;
    _lastCameraRestart = now;
    addLog('Restarting the camera: $reason');
    try {
      await room.restartVideo();
      _syncLocalRenderer(force: true);
      _emit();
    } catch (e) {
      addLog('Camera restart failed: $e');
    }
  }

  // --------------------------------------------------------------- renderers

  void _syncLocalRenderer({bool force = false}) {
    final room = _room;
    if (room == null || !_localRendererInitialized) return;
    final next = room.videoEnabled ? room.localStream : null;
    if (force && next != null) localRenderer.srcObject = null;
    localRenderer.srcObject = next;
  }

  Future<RTCVideoRenderer> _rendererFor(
    Map<String, RTCVideoRenderer> map,
    String key,
  ) {
    final existing = map[key];
    if (existing != null) return Future.value(existing);
    final pendingKey = '${identical(map, _screenRenderers) ? 's' : 'c'}|$key';
    return _pendingRenderers[pendingKey] ??= () async {
      final renderer = RTCVideoRenderer();
      try {
        await renderer.initialize();
        map[key] = renderer;
        return renderer;
      } finally {
        _pendingRenderers.removeWhere((k, _) => k == pendingKey);
      }
    }();
  }

  Future<void> _setScreenRenderer(
    String participantId,
    MediaStream? stream,
  ) async {
    if (stream == null) {
      final removed = _screenRenderers.remove(participantId);
      if (removed != null) {
        removed.srcObject = null;
        await removed.dispose();
      }
      return;
    }
    final renderer = await _rendererFor(_screenRenderers, participantId);
    if (_disposed) return;
    renderer.srcObject = stream;
  }

  // ------------------------------------------------------------------ events

  Future<void> _onRoomEvent(Room room, RoomEvent event) async {
    if (_disposed || !identical(room, _room)) return;
    _logRoomEvent(event);

    switch (event) {
      case RemoteStreamChanged(:final participantId, :final stream):
        if (stream == null) {
          _cameraRenderers[participantId]?.srcObject = null;
        } else {
          final renderer = await _rendererFor(_cameraRenderers, participantId);
          if (_disposed || !identical(room, _room)) return;
          // The stream also carries the microphone: always attach it; the
          // tile decides between video and avatar.
          renderer.srcObject = stream;
        }
      case VideoStateChanged(:final participantId, :final enabled):
        if (participantId == room.selfId) {
          _syncLocalRenderer(force: enabled);
        } else if (enabled) {
          // Rebind: the native renderer picks the stream's first video
          // track when srcObject is set, which may predate the track.
          final stream = room.remoteStreams[participantId];
          final renderer = _cameraRenderers[participantId];
          if (stream != null && renderer != null) renderer.srcObject = stream;
        }
      case AudioStateChanged():
        _syncLocalRenderer();
      case ConnectionError(:final participantId, :final error)
          when participantId == null &&
              (error.code == P2PErrorCode.mediaFailure ||
                  error.code == P2PErrorCode.permissionDenied):
        final message = error.message.toLowerCase();
        if (message.contains('video track ended')) {
          unawaited(_restartCamera('the camera track ended'));
        } else if (message.contains('camera')) {
          _notice(MeetingNoticeKind.cameraFailed, error.message);
        } else if (message.contains('microphone')) {
          _notice(MeetingNoticeKind.microphoneFailed, error.message);
        }
      case ParticipantLeft(:final participant, :final reason):
        if (!expectHost &&
            participant.isHost &&
            reason == ParticipantLeaveReason.connectionLost) {
          _hostLost = true;
        }
        final removed = _cameraRenderers.remove(participant.id);
        if (removed != null) {
          removed.srcObject = null;
          await removed.dispose();
        }
        await _setScreenRenderer(participant.id, null);
        if (_focus?.participantId == participant.id) _focus = null;
      case ScreenShareStream(:final participantId, :final stream):
        await _setScreenRenderer(participantId, stream);
        _focus ??= MeetingFocus.share(participantId);
      case ScreenShareStopped(:final participantId):
        await _setScreenRenderer(participantId, null);
        if (_focus?.kind == MeetingFocusKind.share &&
            _focus?.participantId == participantId) {
          _focus = null;
        }
        if (participantId == room.selfId) await _screenShareStopped();
      case RoomClosed() || RoomLeft():
        if (_rejoining) return;
        await _screenShareStopped();
        if (!_disposed && _phase != MeetingPhase.ended) {
          _phase = MeetingPhase.ended;
          notifyListeners();
        }
        return;
      default:
        break;
    }
    if (!_disposed) _emit();
  }

  void _logRoomEvent(RoomEvent event) {
    switch (event) {
      case ConnectionStateChanged(:final state):
        addLog('Room connectionState -> ${state.name}');
      case ParticipantJoined(:final participant):
        addLog('Joined: ${participant.displayName ?? participant.id}');
      case ParticipantLeft(:final participant, :final reason):
        addLog('Left: ${participant.displayName ?? participant.id} '
            '(${reason.name})');
      case ParticipantConnectionChanged(:final participantId, :final state):
        addLog('Peer $participantId -> ${state.name}');
      case Reconnecting(:final participantId, :final attempt):
        addLog('Reconnecting $participantId (attempt $attempt)');
      case Reconnected(:final participantId):
        addLog('Reconnected $participantId');
      case ConnectionError(:final participantId, :final error):
        addLog('ConnectionError (${participantId ?? "room"}): '
            '${error.code.name} - ${error.message}');
      default:
        break;
    }
  }

  void _emit() {
    final room = _room;
    if (room == null || _disposed) return;
    final focus = _focus;
    if (focus != null) {
      if (focus.kind == MeetingFocusKind.share &&
          !room.screenShare.isActive(focus.participantId)) {
        _focus = null;
      } else if (focus.kind == MeetingFocusKind.camera &&
          !room.participants.any((p) => p.id == focus.participantId)) {
        _focus = null;
      }
    }
    _participants = room.participants;
    _activeShares = room.screenShare.active;
    _connectionState = _rejoining
        ? RoomConnectionState.reconnecting
        : room.info.connectionState;
    _audioEnabled = room.audioEnabled;
    _videoEnabled = room.videoEnabled;
    _isScreenSharing = room.screenShare.isSharing;
    _isHost = room.isHost;
    _phase = MeetingPhase.connected;
    notifyListeners();
  }

  // ------------------------------------------------------------------- focus

  /// Shows the screen share of [participantId] on the stage.
  void focusShare(String participantId) {
    _focus = MeetingFocus.share(participantId);
    _emit();
  }

  /// Shows the camera of [participantId] on the stage.
  void focusParticipant(String participantId) {
    _focus = MeetingFocus.camera(participantId);
    _emit();
  }

  /// Returns to the automatic layout.
  void clearFocus() {
    if (_focus == null) return;
    _focus = null;
    _emit();
  }

  // ----------------------------------------------------------------- devices

  /// Reloads the microphone, speaker and camera lists.
  Future<void> refreshDevices() async {
    final room = _room;
    if (room == null || _disposed) return;
    try {
      _devices = await room.devices();
    } catch (_) {
      _devices = const [];
    }
    _emit();
  }

  /// Routes the microphone to [deviceId] (null: system default).
  Future<void> selectMicrophone(String? deviceId) async {
    final room = _room;
    if (room == null) return;
    _selectedMicId = deviceId;
    try {
      if (deviceId != null) await room.selectAudioInput(deviceId);
    } catch (e) {
      _notice(MeetingNoticeKind.deviceFailed, e);
    }
    _emit();
  }

  /// Routes playback to [deviceId] (null: system default).
  Future<void> selectSpeaker(String? deviceId) async {
    final room = _room;
    if (room == null) return;
    _selectedSpeakerId = deviceId;
    try {
      if (deviceId != null) {
        if (kIsWeb) {
          for (final renderer in <RTCVideoRenderer>[
            localRenderer,
            ..._cameraRenderers.values,
            ..._screenRenderers.values,
          ]) {
            try {
              await renderer.audioOutput(deviceId);
            } catch (_) {}
          }
        } else {
          await room.selectAudioOutput(deviceId);
        }
      }
    } catch (e) {
      _notice(MeetingNoticeKind.deviceFailed, e);
    }
    _emit();
  }

  /// Routes the camera to [deviceId]; remembered while the camera is off.
  Future<void> selectCamera(String? deviceId) async {
    final room = _room;
    if (room == null) return;
    _selectedCameraId = deviceId;
    try {
      if (deviceId != null && room.videoEnabled) {
        await room.selectVideoInput(deviceId);
        _syncLocalRenderer(force: true);
      }
    } catch (e) {
      _notice(MeetingNoticeKind.cameraFailed, e);
    }
    _emit();
  }

  // -------------------------------------------------------------------- chat

  void _onIncomingChatMessage(String senderId, String text) {
    final room = _room;
    if (room == null) return;
    final sender = room.participants.where((p) => p.id == senderId).firstOrNull;
    _chatMessages.add(MeetingChatEntry(
      id: '${DateTime.now().microsecondsSinceEpoch}_$senderId',
      senderId: senderId,
      senderName: sender?.displayName ??
          senderId.substring(0, senderId.length.clamp(0, 6)),
      text: text,
      timestamp: DateTime.now(),
      isSelf: false,
    ));
    if (!_isChatOpen) _unreadChatCount++;
    _emit();
  }

  /// Sends a chat message to everybody.
  Future<void> sendChatMessage(String text) async {
    final room = _room;
    final chat = _chat;
    final trimmed = text.trim();
    if (room == null || chat == null || trimmed.isEmpty) return;
    _chatMessages.add(MeetingChatEntry(
      id: '${DateTime.now().microsecondsSinceEpoch}_self',
      senderId: room.selfId,
      senderName: _displayName,
      text: trimmed,
      timestamp: DateTime.now(),
      isSelf: true,
    ));
    _emit();
    await chat.sendMessage(trimmed);
  }

  /// Tells the controller whether the chat is visible (resets the unread
  /// counter while it is).
  void setChatOpen(bool open) {
    _isChatOpen = open;
    if (open && _unreadChatCount > 0) {
      _unreadChatCount = 0;
      _emit();
    }
  }

  // ------------------------------------------------------------------- media

  /// Mutes or unmutes the microphone (starts it if it never ran).
  Future<void> toggleMic() async {
    final room = _room;
    if (room == null) return;
    try {
      if (!room.audioEnabled) {
        await room.enableAudio(deviceId: _selectedMicId);
        _audioMuted = false;
      } else {
        _audioMuted = !_audioMuted;
        await room.muteAudio(_audioMuted);
      }
    } catch (e) {
      _notice(MeetingNoticeKind.microphoneFailed, e);
    }
    _emit();
  }

  /// Turns the camera on or off.
  Future<void> toggleCamera() async {
    final room = _room;
    if (room == null) return;
    try {
      if (room.videoEnabled) {
        await room.disableVideo();
      } else {
        await room.enableVideo(
          config: _selectedCameraId == null
              ? null
              : room.config.media.video.copyWith(deviceId: _selectedCameraId),
        );
      }
      _syncLocalRenderer(force: true);
    } catch (e) {
      _notice(MeetingNoticeKind.cameraFailed, e);
    }
    _emit();
  }

  /// Front/rear camera on phones, next camera elsewhere.
  Future<void> flipCamera() async {
    final room = _room;
    if (room == null || !room.videoEnabled) return;
    try {
      await room.switchCamera();
      _syncLocalRenderer(force: true);
    } catch (e) {
      _notice(MeetingNoticeKind.cameraFailed, e);
    }
    _emit();
  }

  /// Starts or stops sharing the screen.
  Future<void> toggleScreenShare() async {
    final room = _room;
    if (room == null) return;
    try {
      if (room.screenShare.isSharing) {
        await room.screenShare.stop();
        await _setScreenRenderer(room.selfId, null);
        await _screenShareStopped();
      } else {
        await onScreenShareStarting?.call();
        String? sourceId;
        if (!kIsWeb && ScreenSources.isSupported) {
          final sources = await ScreenSources.list();
          final picker = screenSourcePicker;
          if (picker != null) {
            sourceId = await picker(sources);
          } else if (sources.isNotEmpty) {
            sourceId = sources.first.id;
          }
        }
        await room.screenShare.start(ScreenCaptureOptions(
          sourceId: sourceId,
          frameRate: 12,
          maxBitrateKbps: 650,
        ));
        // The sharer watches its own share like everyone else.
        await _setScreenRenderer(room.selfId, room.screenShare.localStream);
        _focus ??= MeetingFocus.share(room.selfId);
      }
    } catch (e) {
      await _screenShareStopped();
      _notice(MeetingNoticeKind.screenShareFailed, e);
    }
    _emit();
  }

  Future<void> _screenShareStopped() async {
    try {
      await onScreenShareStopped
          ?.call()
          .timeout(const Duration(seconds: 1), onTimeout: () {});
    } catch (_) {}
  }

  // --------------------------------------------------------------- lifecycle

  /// Leaves the meeting (a host hands the room to someone else).
  Future<void> leave() => _end(forAll: false);

  /// Host: ends the meeting for everybody. Guests simply leave.
  Future<void> endForAll() => _end(forAll: true);

  Future<void> _end({required bool forAll}) async {
    if (_ending || _disposed) return;
    _ending = true;
    _waitRetryTimer?.cancel();
    try {
      await _screenShareStopped();
      final room = _room;
      final closing =
          forAll && room?.isHost == true ? room?.close() : room?.leave();
      await (closing ?? Future<void>.value())
          .timeout(const Duration(seconds: 4), onTimeout: () {});
      await (_p2p?.dispose() ?? Future<void>.value())
          .timeout(const Duration(seconds: 2), onTimeout: () {});
    } catch (_) {
    } finally {
      if (!_disposed && _phase != MeetingPhase.ended) {
        _phase = MeetingPhase.ended;
        notifyListeners();
      }
    }
  }

  /// Releases the room, streams and renderers. Safe to call more than once.
  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
    _waitRetryTimer?.cancel();
    _healthTimer?.cancel();
    if (_lifecycleObserved) {
      WidgetsBinding.instance.removeObserver(this);
      _lifecycleObserved = false;
    }
    await _networkSub?.cancel();
    await _network.dispose();
    await _screenShareStopped();
    await _eventsSub?.cancel();
    await _deviceChangesSub?.cancel();
    if (_localRendererInitialized) {
      try {
        localRenderer.srcObject = null;
        await localRenderer.dispose();
      } catch (_) {}
    }
    await _disposeRenderers();
    try {
      await _room?.leave();
    } catch (_) {}
    try {
      await _p2p?.dispose();
    } catch (_) {}
    _room = null;
    _p2p = null;
    await _notices.close();
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}

String _randomClientId() {
  final random = Random.secure();
  return List<String>.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
