import 'dart:async';

import 'package:flutter/foundation.dart'
    show
        ChangeNotifier,
        TargetPlatform,
        debugPrint,
        defaultTargetPlatform,
        kIsWeb;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:p2p_rooms/p2p_rooms.dart' hide MeetingSession;
import 'package:quran_meeting/core/services/notification_service.dart';
import 'package:quran_meeting/features/meeting/data/models/mushaf_stroke.dart';
import 'package:quran_meeting/features/meeting/data/services/meeting_mushaf_extension.dart';
import 'package:quran_meeting/features/quran/data/models/quran_note_model.dart';
import 'package:quran_meeting/features/quran/data/services/quran_notes_store.dart';
import 'package:quran_meeting/meeting/meeting_session.dart';
import 'package:quran_meeting/meeting/models/meeting_chat_message.dart';
import 'package:quran_meeting/meeting/services/meeting_chat_extension.dart';
import 'package:quran_meeting/meeting/services/p2p_meeting_service.dart';
import 'package:quran_meeting/schedule/models/scheduled_meeting.dart';

/// Owns one live meeting: connection, media, screen sharing and chat.
///
/// Created by the meeting screen, not globally. All state changes go through
/// [notifyListeners]; widgets read the immutable [session] snapshot.
class MeetingController extends ChangeNotifier {
  MeetingController({required this.meeting, P2PMeetingService? service})
    : _service = service ?? P2PMeetingService();

  final ScheduledMeeting meeting;
  final P2PMeetingService _service;

  P2PRooms? _p2p;
  Room? _room;
  MeetingChatExtension? _chatExtension;
  MeetingMushafExtension? _mushafExtension;
  StreamSubscription<RoomEvent>? _eventsSub;
  StreamSubscription<void>? _deviceChangesSub;

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final Map<String, RTCVideoRenderer> remoteRenderers = {};
  final Map<String, RTCVideoRenderer> screenRenderers = {};
  final List<MeetingChatMessage> _chatMessages = [];
  final List<MushafStroke> _mushafStrokes = [];
  final Map<String, List<QuranNoteModel>> _studentNotesByPeer = {};
  final Map<String, bool> _peerTwoPageSupport = {};
  final List<String> _connectionLogs = [];

  MeetingPhase _phase = MeetingPhase.connecting;
  MeetingSession? _session;
  String? _errorMessage;
  String? _actionError;
  int _waitAttempt = 0;

  bool _audioMuted = false;
  int _unreadChatCount = 0;
  bool _isChatOpen = false;
  bool _isInteractiveMushafOpen = false;
  bool _isMushafFullScreen = false;
  bool _isMushafTwoPage = false;
  bool? _lastReportedSelfCanTwoPage;
  int _mushafPage = 1;
  bool _disposed = false;
  bool _ending = false;
  bool _localRendererInitialized = false;
  Timer? _waitRetryTimer;

  MeetingFocus? _focus;
  List<MediaDeviceInfo> _devices = const [];
  String? _selectedMicId;
  String? _selectedSpeakerId;
  String? _selectedCameraId;

  MeetingPhase get phase => _phase;
  MeetingSession? get session => _session;
  String? get errorMessage => _errorMessage;
  String? get actionError => _actionError;
  int get waitAttempt => _waitAttempt;
  bool get isEnded => _phase == MeetingPhase.ended;
  bool get isMushafFullScreen => _isMushafFullScreen;

  void toggleMushafFullScreen() {
    _isMushafFullScreen = !_isMushafFullScreen;
    notifyListeners();
  }

  List<String> get connectionLogs => List.unmodifiable(_connectionLogs);

  void _addLog(String message) {
    final now = DateTime.now();
    final ts =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
    final line = '[$ts] $message';
    debugPrint('[MeetingLog] $line');
    _connectionLogs.insert(0, line);
    if (_connectionLogs.length > 250) {
      _connectionLogs.removeLast();
    }
  }

  void clearLogs() {
    _connectionLogs.clear();
    if (_disposed) return;
    notifyListeners();
  }

  Future<void> joinOrStart({
    required String displayName,
    bool audioEnabled = true,
    bool videoEnabled = false,
  }) async {
    if (_disposed || _ending) return;
    _waitRetryTimer?.cancel();
    if (_waitAttempt == 0) {
      _phase = MeetingPhase.connecting;
      notifyListeners();
    }
    try {
      if (!_localRendererInitialized) {
        await localRenderer.initialize();
        _localRendererInitialized = true;
      }
      _addLog(
        'Connecting (${meeting.isHost ? "HOST" : "GUEST"}) room=${meeting.id}, '
        'relays=${P2PMeetingService.defaultNostrRelays.length}, '
        'turn=${P2PMeetingService.hasTurnCredentials}',
      );
      final result = await _service.connect(
        meeting: meeting,
        displayName: displayName,
        audioEnabled: audioEnabled,
        videoEnabled: videoEnabled,
        joinTimeout: meeting.isHost
            ? const Duration(seconds: 45)
            : const Duration(seconds: 20),
        logger: (msg) => _addLog('[P2P] $msg'),
      );
      if (_disposed || _ending) {
        await result.p2p.dispose();
        return;
      }

      _waitAttempt = 0;
      _p2p = result.p2p;
      _room = result.room;
      _audioMuted = result.room.audioMuted;
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        try {
          await result.room.setSpeakerphone(true);
        } catch (_) {}
      }
      _syncLocalRenderer();

      _chatExtension = MeetingChatExtension(
        selfId: result.room.selfId,
        onIncomingMessage: _onIncomingChatMessage,
      );
      result.room.registerExtension(_chatExtension!);

      _mushafExtension = MeetingMushafExtension(
        isHost: result.room.isHost,
        selfId: result.room.selfId,
        onNoteUpsert: (note) {
          unawaited(QuranNotesStore.instance.addOrUpdateNote(note));
        },
        onNoteDelete: (noteId) {
          unawaited(QuranNotesStore.instance.deleteNote(noteId));
        },
        onStudentNotesRequested: () => QuranNotesStore.instance.notes,
        onStudentNotesReceived: (studentId, notes) {
          _studentNotesByPeer[studentId] = List<QuranNoteModel>.from(notes);
          if (!_disposed) notifyListeners();
        },
        onBoardStateChanged: ({required isOpen, required page, twoPage}) {
          _isInteractiveMushafOpen = isOpen;
          _mushafPage = page;
          if (twoPage != null) {
            _isMushafTwoPage = twoPage;
          }
          _emitConnected();
        },
        onPeerTwoPageCapabilityChanged: (peerId, canTwoPage) {
          _peerTwoPageSupport[peerId] = canTwoPage;
          if (result.room.isHost && !canTwoPage && _isMushafTwoPage) {
            _isMushafTwoPage = false;
            unawaited(
              _mushafExtension?.broadcastBoardState(
                isOpen: _isInteractiveMushafOpen,
                page: _mushafPage,
                twoPage: false,
              ),
            );
          }
          _emitConnected();
        },
        onPeerLeft: (peerId) {
          _peerTwoPageSupport.remove(peerId);
          _emitConnected();
        },
        onStrokeAdded: (stroke) {
          _mushafStrokes.add(stroke);
          _emitConnected();
        },
        onStrokeRemoved: (strokeId) {
          _mushafStrokes.removeWhere((s) => s.id == strokeId);
          _emitConnected();
        },
        onPageCleared: (page) {
          _mushafStrokes.removeWhere((s) => s.page == page);
          _emitConnected();
        },
        onSnapshotRequested: () => {
          'open': _isInteractiveMushafOpen,
          'page': _mushafPage,
          'twoPage': _isMushafTwoPage,
          'strokes': _mushafStrokes.map((s) => s.toJson()).toList(),
        },
      );
      result.room.registerExtension(_mushafExtension!);

      _eventsSub = result.room.events.listen(
        _onRoomEvent,
        onDone: () {
          if (!_disposed && _phase != MeetingPhase.ended) {
            _phase = MeetingPhase.ended;
            notifyListeners();
          }
        },
      );
      _deviceChangesSub = result.room.deviceChanges.listen((_) {
        unawaited(refreshDevices());
      });

      // Catch up with shares and streams that started before we subscribed.
      await _reconcileShares();
      unawaited(refreshDevices());
      _addLog(
        'Connected: selfId=${result.room.selfId}, hostId=${result.room.hostId}',
      );
      _emitConnected();
    } on P2PException catch (e) {
      if (_disposed || _ending) return;
      _addLog(
        'P2PException(${e.code.name}): ${e.message}'
        '${e.cause != null ? " | cause=${e.cause}" : ""}',
      );
      final isWaitingError =
          !meeting.isHost &&
          (e.code == P2PErrorCode.joinTimeout ||
              e.code == P2PErrorCode.signalingFailure ||
              e.code == P2PErrorCode.connectionFailed);
      if (isWaitingError) {
        _scheduleAutoRetry(
          displayName: displayName,
          audioEnabled: audioEnabled,
          videoEnabled: videoEnabled,
        );
      } else {
        _waitAttempt = 0;
        _fail(e.message);
      }
    } catch (e) {
      if (_disposed || _ending) return;
      _addLog('Error: $e');
      if (!meeting.isHost) {
        _scheduleAutoRetry(
          displayName: displayName,
          audioEnabled: audioEnabled,
          videoEnabled: videoEnabled,
        );
      } else {
        _waitAttempt = 0;
        _fail(e.toString());
      }
    }
  }

  void _fail(String message) {
    _errorMessage = message;
    _phase = MeetingPhase.failed;
    notifyListeners();
  }

  void _scheduleAutoRetry({
    required String displayName,
    required bool audioEnabled,
    required bool videoEnabled,
  }) {
    _waitAttempt++;
    _phase = MeetingPhase.waitingForHost;
    notifyListeners();
    _waitRetryTimer?.cancel();
    _waitRetryTimer = Timer(const Duration(seconds: 4), () {
      if (_disposed || _ending) return;
      unawaited(
        joinOrStart(
          displayName: displayName,
          audioEnabled: audioEnabled,
          videoEnabled: videoEnabled,
        ),
      );
    });
  }

  void _syncLocalRenderer() {
    final room = _room;
    if (room == null) return;
    // Clear srcObject when the camera is off so the last frame does not
    // freeze.
    localRenderer.srcObject = room.videoEnabled ? room.localStream : null;
  }

  /// Attaches renderers for shares that are already active, so a widget that
  /// missed the original [ScreenShareStream] event still shows the share.
  Future<void> _reconcileShares() async {
    final room = _room;
    if (room == null) return;
    for (final info in room.screenShare.active) {
      if (info.participantId == room.selfId) continue;
      final stream = room.screenShare.streamFor(info.participantId);
      if (stream != null) {
        await _setScreenRenderer(info.participantId, stream);
      }
    }
  }

  Future<void> _setScreenRenderer(
    String participantId,
    MediaStream? stream,
  ) async {
    if (stream == null) {
      final removed = screenRenderers.remove(participantId);
      if (removed != null) {
        removed.srcObject = null;
        await removed.dispose();
      }
      return;
    }

    final renderer = screenRenderers[participantId] ?? RTCVideoRenderer();
    if (!screenRenderers.containsKey(participantId)) {
      await renderer.initialize();
      screenRenderers[participantId] = renderer;
    }
    renderer.srcObject = stream;
  }

  Future<void> _onRoomEvent(RoomEvent event) async {
    final room = _room;
    if (_disposed || room == null) return;

    _logRoomEvent(event);

    if (event is RemoteStreamChanged) {
      final stream = event.stream;
      if (stream == null) {
        // The stream shown for this participant turned out to be a screen
        // share (or went away); the share surface shows it instead.
        remoteRenderers[event.participantId]?.srcObject = null;
      } else {
        final renderer =
            remoteRenderers[event.participantId] ?? RTCVideoRenderer();
        if (!remoteRenderers.containsKey(event.participantId)) {
          await renderer.initialize();
          remoteRenderers[event.participantId] = renderer;
        }
        // Always attach the stream: it also carries the microphone, and the
        // tile itself decides whether to show video or an avatar.
        renderer.srcObject = stream;
      }
    } else if (event is ParticipantLeft) {
      final removed = remoteRenderers.remove(event.participant.id);
      if (removed != null) {
        removed.srcObject = null;
        await removed.dispose();
      }
      await _setScreenRenderer(event.participant.id, null);
      if (_focus?.participantId == event.participant.id) {
        _focus = null;
      }
    } else if (event is ScreenShareStream) {
      await _setScreenRenderer(event.participantId, event.stream);
      // Bring a new share into focus unless the user already chose something.
      _focus ??= MeetingFocus.share(event.participantId);
    } else if (event is ScreenShareStopped) {
      await _setScreenRenderer(event.participantId, null);
      if (_focus?.kind == MeetingFocusKind.share &&
          _focus?.participantId == event.participantId) {
        _focus = null;
      }
      if (event.participantId == room.selfId) {
        await NotificationService.stopScreenShareForegroundService();
      }
    } else if (event is VideoStateChanged || event is AudioStateChanged) {
      _syncLocalRenderer();
    } else if (event is RoomClosed || event is RoomLeft) {
      await NotificationService.stopScreenShareForegroundService();
      if (!_disposed && _phase != MeetingPhase.ended) {
        _phase = MeetingPhase.ended;
        notifyListeners();
      }
      return;
    }

    if (!_disposed) {
      _emitConnected();
    }
  }

  void _logRoomEvent(RoomEvent event) {
    switch (event) {
      case ConnectionStateChanged(:final state):
        _addLog('Room connectionState -> ${state.name}');
      case ParticipantJoined(:final participant):
        _addLog(
          'Joined: ${participant.displayName ?? participant.id} '
          '(${participant.id})',
        );
      case ParticipantLeft(:final participant, :final reason):
        _addLog(
          'Left: ${participant.displayName ?? participant.id} '
          '(${reason.name})',
        );
      case ParticipantConnectionChanged(:final participantId, :final state):
        _addLog('Peer $participantId state -> ${state.name}');
      case Reconnecting(:final participantId, :final attempt, :final delay):
        _addLog(
          'Reconnecting $participantId (attempt $attempt, '
          'delay ${delay.inMilliseconds}ms)',
        );
      case Reconnected(:final participantId):
        _addLog('Reconnected $participantId');
      case ConnectionError(:final participantId, :final error):
        _addLog(
          'ConnectionError (${participantId ?? "room"}): '
          '${error.code.name} - ${error.message}',
        );
      case ScreenShareStream(:final participantId):
        _addLog('ScreenShareStream from $participantId');
      case ScreenShareStopped(:final participantId, :final reason):
        _addLog('ScreenShareStopped $participantId (${reason.name})');
      case RoomClosed():
        _addLog('RoomClosed by host');
      case RoomLeft():
        _addLog('RoomLeft');
      default:
        break;
    }
  }

  // ------------------------------------------------------------------ focus

  /// Shows the screen share of [participantId] in the large view.
  void focusShare(String participantId) {
    _focus = MeetingFocus.share(participantId);
    _emitConnected();
  }

  /// Shows the camera of [participantId] in the large view.
  void focusParticipant(String participantId) {
    _focus = MeetingFocus.camera(participantId);
    _emitConnected();
  }

  /// Returns to the automatic layout.
  void clearFocus() {
    if (_focus == null) return;
    _focus = null;
    _emitConnected();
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
    _emitConnected();
  }

  /// Routes the microphone to [deviceId]; empty string means the system
  /// default.
  Future<void> selectMicrophone(String? deviceId) async {
    final room = _room;
    if (room == null) return;
    _selectedMicId = deviceId;
    try {
      if (deviceId != null) {
        await room.selectAudioInput(deviceId);
      }
      _emitConnected();
    } on P2PException catch (e) {
      _emitConnected(actionError: e.message);
    } catch (e) {
      _emitConnected(actionError: e.toString());
    }
  }

  /// Routes playback to [deviceId]. In a browser, playback is routed per
  /// renderer, so every current renderer is moved.
  Future<void> selectSpeaker(String? deviceId) async {
    final room = _room;
    if (room == null) return;
    _selectedSpeakerId = deviceId;
    try {
      if (deviceId != null) {
        if (kIsWeb) {
          for (final renderer in <RTCVideoRenderer>[
            localRenderer,
            ...remoteRenderers.values,
            ...screenRenderers.values,
          ]) {
            try {
              await renderer.audioOutput(deviceId);
            } catch (_) {}
          }
        } else {
          await room.selectAudioOutput(deviceId);
        }
      }
      _emitConnected();
    } on P2PException catch (e) {
      _emitConnected(actionError: e.message);
    } catch (e) {
      _emitConnected(actionError: e.toString());
    }
  }

  /// Routes the camera to [deviceId]; when the camera is off the choice is
  /// remembered and used the next time it turns on.
  Future<void> selectCamera(String? deviceId) async {
    final room = _room;
    if (room == null) return;
    _selectedCameraId = deviceId;
    try {
      if (deviceId != null && room.videoEnabled) {
        await room.selectVideoInput(deviceId);
      }
      _emitConnected();
    } on P2PException catch (e) {
      _emitConnected(actionError: e.message);
    } catch (e) {
      _emitConnected(actionError: e.toString());
    }
  }

  // -------------------------------------------------------------------- chat

  void _onIncomingChatMessage(String senderId, String text) {
    final room = _room;
    if (room == null) return;

    final sender = room.participants.where((p) => p.id == senderId).firstOrNull;
    final senderName =
        sender?.displayName ??
        senderId.substring(0, senderId.length.clamp(0, 6));

    _chatMessages.add(
      MeetingChatMessage(
        id: '${DateTime.now().microsecondsSinceEpoch}_$senderId',
        senderId: senderId,
        senderName: senderName,
        text: text,
        timestamp: DateTime.now(),
        isSelf: false,
      ),
    );
    if (!_isChatOpen) {
      _unreadChatCount++;
    }
    _emitConnected();
  }

  Future<void> sendChatMessage(String text) async {
    final room = _room;
    final chat = _chatExtension;
    final trimmed = text.trim();
    if (room == null || chat == null || trimmed.isEmpty) return;

    final selfParticipant = room.participants
        .where((p) => p.isSelf)
        .firstOrNull;
    final selfName = selfParticipant?.displayName ?? '';

    _chatMessages.add(
      MeetingChatMessage(
        id: '${DateTime.now().microsecondsSinceEpoch}_self',
        senderId: room.selfId,
        senderName: selfName,
        text: trimmed,
        timestamp: DateTime.now(),
        isSelf: true,
      ),
    );
    _emitConnected();
    await chat.sendMessage(trimmed);
  }

  void setChatOpen(bool open) {
    _isChatOpen = open;
    if (open && _unreadChatCount > 0) {
      _unreadChatCount = 0;
      _emitConnected();
    }
  }

  // ------------------------------------------------------------------ media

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
      _emitConnected();
    } on P2PException catch (e) {
      _emitConnected(actionError: e.message);
    } catch (e) {
      _emitConnected(actionError: e.toString());
    }
  }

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
              : VideoConfig(deviceId: _selectedCameraId),
        );
      }
      _syncLocalRenderer();
      _emitConnected();
    } on P2PException catch (e) {
      _emitConnected(actionError: e.message);
    } catch (e) {
      _emitConnected(actionError: e.toString());
    }
  }

  Future<void> flipCamera() async {
    final room = _room;
    if (room == null || !room.videoEnabled) return;
    try {
      await room.switchCamera();
    } on P2PException catch (e) {
      _emitConnected(actionError: e.message);
    } catch (e) {
      _emitConnected(actionError: e.toString());
    }
  }

  Future<void> toggleScreenShare() async {
    final room = _room;
    if (room == null) return;
    try {
      if (room.screenShare.isSharing) {
        await room.screenShare.stop();
        await _setScreenRenderer(room.selfId, null);
        await NotificationService.stopScreenShareForegroundService();
      } else {
        await NotificationService.startScreenShareForegroundService(
          title: meeting.title,
        );
        String? sourceId;
        if (!kIsWeb && ScreenSources.isSupported) {
          final sources = await ScreenSources.list();
          if (sources.isNotEmpty) {
            sourceId = sources.first.id;
          }
        }
        await room.screenShare.start(
          ScreenCaptureOptions(
            sourceId: sourceId,
            frameRate: 12,
            maxBitrateKbps: 650,
          ),
        );
        // The sharer watches their own share like everyone else.
        await _setScreenRenderer(room.selfId, room.screenShare.localStream);
        _focus ??= MeetingFocus.share(room.selfId);
      }
      _emitConnected();
    } on P2PException catch (e) {
      await NotificationService.stopScreenShareForegroundService();
      _emitConnected(actionError: e.message);
    } catch (e) {
      await NotificationService.stopScreenShareForegroundService();
      _emitConnected(actionError: e.toString());
    }
  }

  // ---------------------------------------------------------------- lifecycle

  Future<void> leaveMeeting() async {
    if (_ending || _disposed) return;
    _ending = true;
    try {
      await _stopForegroundServiceSafely();
      await (_room?.leave() ?? Future<void>.value()).timeout(
        const Duration(seconds: 4),
        onTimeout: () {},
      );
      await (_p2p?.dispose() ?? Future<void>.value()).timeout(
        const Duration(seconds: 2),
        onTimeout: () {},
      );
    } catch (_) {
    } finally {
      if (!_disposed && _phase != MeetingPhase.ended) {
        _phase = MeetingPhase.ended;
        notifyListeners();
      }
    }
  }

  Future<void> endMeetingForAll() async {
    if (_ending || _disposed) return;
    _ending = true;
    try {
      await _stopForegroundServiceSafely();
      final closeFuture = _room?.isHost == true
          ? _room?.close()
          : _room?.leave();
      await (closeFuture ?? Future<void>.value()).timeout(
        const Duration(seconds: 4),
        onTimeout: () {},
      );
      await (_p2p?.dispose() ?? Future<void>.value()).timeout(
        const Duration(seconds: 2),
        onTimeout: () {},
      );
    } catch (_) {
    } finally {
      if (!_disposed && _phase != MeetingPhase.ended) {
        _phase = MeetingPhase.ended;
        notifyListeners();
      }
    }
  }

  Future<void> _stopForegroundServiceSafely() async {
    try {
      await NotificationService.stopScreenShareForegroundService().timeout(
        const Duration(seconds: 1),
        onTimeout: () {},
      );
    } catch (_) {}
  }

  void _emitConnected({String? actionError}) {
    final room = _room;
    if (room == null || _disposed) return;
    // Drop a focus that points at something that no longer exists.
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
    _actionError = actionError;
    _phase = MeetingPhase.connected;
    _session = MeetingSession(
      room: room,
      participants: room.participants,
      chatMessages: List<MeetingChatMessage>.unmodifiable(_chatMessages),
      connectionState: room.info.connectionState,
      audioEnabled: room.audioEnabled,
      audioMuted: _audioMuted,
      videoEnabled: room.videoEnabled,
      isScreenSharing: room.screenShare.isSharing,
      activeShares: room.screenShare.active,
      unreadChatCount: _unreadChatCount,
      devices: _devices,
      focus: _focus,
      selectedMicId: _selectedMicId,
      selectedSpeakerId: _selectedSpeakerId,
      selectedCameraId: _selectedCameraId,
      isInteractiveMushafOpen: _isInteractiveMushafOpen,
      mushafPage: _mushafPage,
      isMushafTwoPage: _isMushafTwoPage,
      allStudentsSupportTwoPage: _peerTwoPageSupport.values.every((v) => v),
      mushafStrokes: List<MushafStroke>.unmodifiable(_mushafStrokes),
    );
    notifyListeners();
  }

  // --------------------------------------------------- Teacher Mushaf & Notes

  List<QuranNoteModel> notesForStudent(String studentId) =>
      List<QuranNoteModel>.unmodifiable(
        _studentNotesByPeer[studentId] ?? const [],
      );

  Future<void> requestStudentNotes(String studentId) async {
    await _mushafExtension?.requestStudentNotes(studentId);
  }

  Future<void> upsertTeacherNote(
    QuranNoteModel note, {
    String? targetStudentId,
  }) async {
    if (targetStudentId != null) {
      final list = _studentNotesByPeer.putIfAbsent(
        targetStudentId,
        () => <QuranNoteModel>[],
      );
      final idx = list.indexWhere((n) => n.id == note.id);
      if (idx >= 0) {
        list[idx] = note;
      } else {
        list.insert(0, note);
      }
      notifyListeners();
      await _mushafExtension?.broadcastNoteUpsert(note, to: targetStudentId);
    } else {
      await QuranNotesStore.instance.addOrUpdateNote(note);
      await _mushafExtension?.broadcastNoteUpsert(note);
    }
  }

  Future<void> deleteTeacherNote(
    String noteId, {
    String? targetStudentId,
  }) async {
    if (targetStudentId != null) {
      _studentNotesByPeer[targetStudentId]?.removeWhere((n) => n.id == noteId);
      notifyListeners();
      await _mushafExtension?.broadcastNoteDelete(noteId, to: targetStudentId);
    } else {
      await QuranNotesStore.instance.deleteNote(noteId);
      await _mushafExtension?.broadcastNoteDelete(noteId);
    }
  }

  void reportSelfTwoPageCapability(bool canTwoPage) {
    final room = _room;
    if (room == null || room.isHost) return;
    if (_lastReportedSelfCanTwoPage == canTwoPage) return;
    _lastReportedSelfCanTwoPage = canTwoPage;
    unawaited(_mushafExtension?.sendTwoPageCapability(canTwoPage));
  }

  Future<void> setInteractiveMushaf({
    required bool isOpen,
    int? page,
    bool? twoPage,
  }) async {
    _isInteractiveMushafOpen = isOpen;
    if (!isOpen) _isMushafFullScreen = false;
    if (page != null) _mushafPage = page;
    final allSupportTwoPage = _peerTwoPageSupport.values.every((v) => v);
    if (!allSupportTwoPage) {
      _isMushafTwoPage = false;
    } else if (twoPage != null) {
      _isMushafTwoPage = twoPage;
    }
    _emitConnected();
    await _mushafExtension?.broadcastBoardState(
      isOpen: _isInteractiveMushafOpen,
      page: _mushafPage,
      twoPage: _isMushafTwoPage,
    );
  }

  Future<void> addMushafStroke(MushafStroke stroke) async {
    _mushafStrokes.add(stroke);
    _emitConnected();
    await _mushafExtension?.broadcastStroke(stroke);
  }

  Future<void> eraseMushafStroke(String strokeId) async {
    _mushafStrokes.removeWhere((s) => s.id == strokeId);
    _emitConnected();
    await _mushafExtension?.broadcastEraseStroke(strokeId);
  }

  Future<void> undoLastMushafStroke(int page) async {
    final idx = _mushafStrokes.lastIndexWhere((s) => s.page == page);
    if (idx < 0) return;
    final removed = _mushafStrokes.removeAt(idx);
    _emitConnected();
    await _mushafExtension?.broadcastEraseStroke(removed.id);
  }

  Future<void> clearMushafPage(int page) async {
    _mushafStrokes.removeWhere((s) => s.page == page);
    _emitConnected();
    await _mushafExtension?.broadcastClearPage(page);
  }

  /// Releases the room, streams and renderers. Safe to call more than once.
  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
    _waitRetryTimer?.cancel();
    try {
      await NotificationService.stopScreenShareForegroundService();
    } catch (_) {}
    await _eventsSub?.cancel();
    await _deviceChangesSub?.cancel();
    if (_localRendererInitialized) {
      try {
        localRenderer.srcObject = null;
        await localRenderer.dispose();
      } catch (_) {}
    }
    for (final renderer in remoteRenderers.values) {
      try {
        renderer.srcObject = null;
        await renderer.dispose();
      } catch (_) {}
    }
    remoteRenderers.clear();
    for (final renderer in screenRenderers.values) {
      try {
        renderer.srcObject = null;
        await renderer.dispose();
      } catch (_) {}
    }
    screenRenderers.clear();
    try {
      await _room?.leave();
    } catch (_) {}
    try {
      await _p2p?.dispose();
    } catch (_) {}
    _room = null;
    _p2p = null;
    _session = null;
    _chatMessages.clear();
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}
