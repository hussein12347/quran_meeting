import 'dart:async';

import 'package:flutter/material.dart';
import 'package:p2p_rooms/meeting_ui.dart';
import 'package:p2p_rooms/p2p_rooms.dart' hide MeetingSession;
import 'package:qcf_quran_plus/qcf_quran_plus.dart' show WordHighlight;
import 'package:quran_meeting/features/meeting/data/models/mushaf_stroke.dart';
import 'package:quran_meeting/features/meeting/data/services/meeting_mushaf_extension.dart';
import 'package:quran_meeting/features/quran/data/models/quran_note_model.dart';
import 'package:quran_meeting/features/quran/data/services/quran_notes_store.dart';
import 'package:quran_meeting/features/quran/data/services/quran_tarteel_service.dart';
import 'package:quran_meeting/schedule/models/scheduled_meeting.dart';

/// Live recitation state of a student streamed to the teacher.
@immutable
class StudentRecitationState {
  const StudentRecitationState({
    this.isListening = false,
    this.isInitializing = false,
    this.statusMessage,
    this.errorMessage,
    this.highlights = const [],
    this.errors = const [],
  });

  final bool isListening;
  final bool isInitializing;
  final String? statusMessage;
  final String? errorMessage;
  final List<WordHighlight> highlights;
  final List<DetectedRecitationError> errors;

  DetectedRecitationError? errorForWord(int surah, int ayah, int wordIndex) {
    for (final err in errors) {
      if (err.surah == surah &&
          err.ayah == ayah &&
          err.wordIndex == wordIndex) {
        return err;
      }
    }
    return null;
  }

  DetectedRecitationError? latestErrorForAyah(int surah, int ayah) {
    for (final err in errors) {
      if (err.surah == surah && err.ayah == ayah) return err;
    }
    return null;
  }
}

/// The Quran part of a meeting: the shared interactive Mushaf board and the
/// teacher's notes on students.
///
/// It plugs into the package's generic [MeetingRoomController] through
/// [createExtension] (registered on every room, rejoins included) and owns
/// its own state, so a rejoin keeps the board.
class QuranMeetingFeature extends ChangeNotifier {
  QuranMeetingFeature({required this.meeting});

  final ScheduledMeeting meeting;

  MeetingRoomController? _room;
  MeetingMushafExtension? _extension;

  final List<MushafStroke> _strokes = [];
  final Map<String, List<QuranNoteModel>> _studentNotes = {};
  final Map<String, StudentRecitationState> _studentRecitations = {};
  final Map<String, bool> _peerTwoPageSupport = {};
  QuranTarteelService? _studentTarteel;
  String? _recitationTeacherId;
  bool _isOpen = false;
  bool _isFullScreen = false;
  bool _isTwoPage = false;
  bool? _lastReportedSelfCanTwoPage;
  int _page = 1;

  /// Connects the feature to the meeting controller (call once).
  void bind(MeetingRoomController room) {
    _room = room;
    // Participants and the host flag come from the meeting.
    room.addListener(notifyListeners);
  }

  bool get isHost => _room?.isHost ?? meeting.isHost;
  List<ParticipantInfo> get participants => _room?.participants ?? const [];

  bool get isMushafOpen => _isOpen;
  bool get isMushafFullScreen => _isOpen && _isFullScreen;
  bool get isMushafTwoPage => _isTwoPage;
  int get mushafPage => _page;
  List<MushafStroke> get mushafStrokes => List.unmodifiable(_strokes);
  bool get allStudentsSupportTwoPage =>
      _peerTwoPageSupport.values.every((v) => v);

  /// Builds the board's room extension for [room].
  RoomExtension createExtension(Room room) {
    _peerTwoPageSupport.clear();
    _lastReportedSelfCanTwoPage = null;
    return _extension = MeetingMushafExtension(
      isHost: room.isHost,
      selfId: room.selfId,
      onNoteUpsert: (note) {
        unawaited(QuranNotesStore.instance.addOrUpdateNote(note));
      },
      onNoteDelete: (noteId) {
        unawaited(QuranNotesStore.instance.deleteNote(noteId));
      },
      onStudentNotesRequested: () => QuranNotesStore.instance.notes,
      onStudentNotesReceived: (studentId, notes) {
        _studentNotes[studentId] = List<QuranNoteModel>.from(notes);
        notifyListeners();
      },
      onBoardStateChanged: ({required isOpen, required page, twoPage}) {
        _isOpen = isOpen;
        if (!isOpen) _isFullScreen = false;
        _page = page;
        if (twoPage != null) _isTwoPage = twoPage;
        notifyListeners();
      },
      onPeerTwoPageCapabilityChanged: (peerId, canTwoPage) {
        _peerTwoPageSupport[peerId] = canTwoPage;
        if (room.isHost && !canTwoPage && _isTwoPage) {
          _isTwoPage = false;
          unawaited(_extension?.broadcastBoardState(
            isOpen: _isOpen,
            page: _page,
            twoPage: false,
          ));
        }
        notifyListeners();
      },
      onPeerLeft: (peerId) {
        _peerTwoPageSupport.remove(peerId);
        _studentRecitations.remove(peerId);
        notifyListeners();
      },
      onRecitationStartRequested: ({
        required teacherId,
        required surah,
        required ayah,
      }) {
        unawaited(
          _handleRemoteRecitationStart(
            teacherId: teacherId,
            surah: surah,
            ayah: ayah,
          ),
        );
      },
      onRecitationStopRequested: () {
        unawaited(_handleRemoteRecitationStop());
      },
      onRecitationClearRequested: () {
        _studentTarteel?.clearSessionHighlights();
      },
      onRecitationSyncReceived: (studentId, data) {
        _applyStudentRecitationSync(studentId, data);
      },
      onStrokeAdded: (stroke) {
        // Snapshots replay every stroke (after a rejoin or a rebuilt link),
        // so adding must be idempotent.
        final index = _strokes.indexWhere((s) => s.id == stroke.id);
        if (index >= 0) {
          _strokes[index] = stroke;
        } else {
          _strokes.add(stroke);
        }
        notifyListeners();
      },
      onStrokeRemoved: (strokeId) {
        _strokes.removeWhere((s) => s.id == strokeId);
        notifyListeners();
      },
      onPageCleared: (page) {
        _strokes.removeWhere((s) => s.page == page);
        notifyListeners();
      },
      onSnapshotRequested: () => {
        'open': _isOpen,
        'page': _page,
        'twoPage': _isTwoPage,
        'strokes': _strokes.map((s) => s.toJson()).toList(),
      },
    );
  }

  void toggleMushafFullScreen() {
    _isFullScreen = !_isFullScreen;
    notifyListeners();
  }

  Future<void> setInteractiveMushaf({
    required bool isOpen,
    int? page,
    bool? twoPage,
  }) async {
    _isOpen = isOpen;
    if (!isOpen) _isFullScreen = false;
    if (page != null) _page = page;
    if (!allStudentsSupportTwoPage) {
      _isTwoPage = false;
    } else if (twoPage != null) {
      _isTwoPage = twoPage;
    }
    notifyListeners();
    await _extension?.broadcastBoardState(
      isOpen: _isOpen,
      page: _page,
      twoPage: _isTwoPage,
    );
  }

  void reportSelfTwoPageCapability(bool canTwoPage) {
    if (isHost || _lastReportedSelfCanTwoPage == canTwoPage) return;
    _lastReportedSelfCanTwoPage = canTwoPage;
    unawaited(_extension?.sendTwoPageCapability(canTwoPage));
  }

  Future<void> addMushafStroke(MushafStroke stroke) async {
    _strokes.add(stroke);
    notifyListeners();
    await _extension?.broadcastStroke(stroke);
  }

  Future<void> eraseMushafStroke(String strokeId) async {
    _strokes.removeWhere((s) => s.id == strokeId);
    notifyListeners();
    await _extension?.broadcastEraseStroke(strokeId);
  }

  Future<void> undoLastMushafStroke(int page) async {
    final idx = _strokes.lastIndexWhere((s) => s.page == page);
    if (idx < 0) return;
    final removed = _strokes.removeAt(idx);
    notifyListeners();
    await _extension?.broadcastEraseStroke(removed.id);
  }

  Future<void> clearMushafPage(int page) async {
    _strokes.removeWhere((s) => s.page == page);
    notifyListeners();
    await _extension?.broadcastClearPage(page);
  }

  // ----------------------------------------------------- teacher notes

  List<QuranNoteModel> notesForStudent(String studentId) =>
      List<QuranNoteModel>.unmodifiable(_studentNotes[studentId] ?? const []);

  Future<void> requestStudentNotes(String studentId) async {
    await _extension?.requestStudentNotes(studentId);
  }

  Future<void> upsertTeacherNote(
    QuranNoteModel note, {
    String? targetStudentId,
  }) async {
    if (targetStudentId != null) {
      final list = _studentNotes.putIfAbsent(targetStudentId, () => []);
      final idx = list.indexWhere((n) => n.id == note.id);
      if (idx >= 0) {
        list[idx] = note;
      } else {
        list.insert(0, note);
      }
      notifyListeners();
      await _extension?.broadcastNoteUpsert(note, to: targetStudentId);
    } else {
      await QuranNotesStore.instance.addOrUpdateNote(note);
      await _extension?.broadcastNoteUpsert(note);
    }
  }

  Future<void> deleteTeacherNote(
    String noteId, {
    String? targetStudentId,
  }) async {
    if (targetStudentId != null) {
      _studentNotes[targetStudentId]?.removeWhere((n) => n.id == noteId);
      notifyListeners();
      await _extension?.broadcastNoteDelete(noteId, to: targetStudentId);
    } else {
      await QuranNotesStore.instance.deleteNote(noteId);
      await _extension?.broadcastNoteDelete(noteId);
    }
  }

  // --------------------------------------------------- student recitation sync

  bool get isStudentReciting =>
      !isHost && (_studentTarteel?.isListening ?? false);

  StudentRecitationState recitationForStudent(String studentId) =>
      _studentRecitations[studentId] ?? const StudentRecitationState();

  Future<void> startStudentRecitation({
    required String studentId,
    required int surah,
    required int ayah,
  }) async {
    final prev = recitationForStudent(studentId);
    _studentRecitations[studentId] = StudentRecitationState(
      isListening: prev.isListening,
      isInitializing: true,
      statusMessage: 'جاري بدء التسميع عند الطالب...',
      highlights: prev.highlights,
      errors: prev.errors,
    );
    notifyListeners();
    await _extension?.sendRecitationStart(
      studentId: studentId,
      surah: surah,
      ayah: ayah,
    );
  }

  Future<void> stopStudentRecitation({required String studentId}) async {
    final prev = recitationForStudent(studentId);
    _studentRecitations[studentId] = StudentRecitationState(
      isListening: false,
      isInitializing: false,
      statusMessage: 'تم إيقاف التسميع',
      highlights: prev.highlights,
      errors: prev.errors,
    );
    notifyListeners();
    await _extension?.sendRecitationStop(studentId: studentId);
  }

  Future<void> clearStudentRecitation({required String studentId}) async {
    final prev = recitationForStudent(studentId);
    _studentRecitations[studentId] = StudentRecitationState(
      isListening: prev.isListening,
      isInitializing: prev.isInitializing,
      statusMessage: prev.statusMessage,
    );
    notifyListeners();
    await _extension?.sendRecitationClear(studentId: studentId);
  }

  QuranTarteelService _ensureStudentTarteel() {
    var service = _studentTarteel;
    if (service != null) return service;
    service = QuranTarteelService();
    service.addListener(_syncStudentTarteelToTeacher);
    _studentTarteel = service;
    return service;
  }

  Future<void> _handleRemoteRecitationStart({
    required String teacherId,
    required int surah,
    required int ayah,
  }) async {
    _recitationTeacherId = teacherId;
    final service = _ensureStudentTarteel();
    _syncStudentTarteelToTeacher();
    await service.startListening(surah: surah, ayah: ayah);
    _syncStudentTarteelToTeacher();
  }

  Future<void> _handleRemoteRecitationStop() async {
    final service = _studentTarteel;
    if (service == null) return;
    await service.stopListening();
    _syncStudentTarteelToTeacher();
  }

  void _syncStudentTarteelToTeacher() {
    final service = _studentTarteel;
    final teacherId = _recitationTeacherId;
    if (service == null || teacherId == null) return;
    final payload = <String, dynamic>{
      'isListening': service.isListening,
      'isInitializing': service.isInitializing,
      if (service.statusMessage != null) 'statusMessage': service.statusMessage,
      if (service.errorMessage != null) 'errorMessage': service.errorMessage,
      'highlights': [
        for (final h in service.liveWordHighlights)
          {
            'surah': h.surah,
            'ayah': h.verseNumber,
            'wordIndex': h.wordIndex,
            if (h.backgroundColor != null) 'bg': h.backgroundColor!.toARGB32(),
            if (h.textColor != null) 'fg': h.textColor!.toARGB32(),
          },
      ],
      'errors': [
        for (final err in service.detectedErrors)
          {
            'surah': err.surah,
            'ayah': err.ayah,
            'wordIndex': err.wordIndex,
            'summary': err.summary,
            'ts': err.timestamp.millisecondsSinceEpoch,
          },
      ],
    };
    unawaited(_extension?.sendRecitationSync(payload, to: teacherId));
    notifyListeners();
  }

  void _applyStudentRecitationSync(
    String studentId,
    Map<String, dynamic> data,
  ) {
    final rawHighlights = data['highlights'];
    final highlights = <WordHighlight>[
      if (rawHighlights is List)
        for (final item in rawHighlights.whereType<Map>())
          WordHighlight(
            surah: (item['surah'] as num?)?.toInt() ?? 1,
            verseNumber: (item['ayah'] as num?)?.toInt() ?? 1,
            wordIndex: (item['wordIndex'] as num?)?.toInt() ?? 0,
            backgroundColor: Color(
              (item['bg'] as num?)?.toInt() ?? 0x33F59E0B,
            ),
            textColor: item['fg'] is num
                ? Color((item['fg'] as num).toInt())
                : null,
          ),
    ];

    final rawErrors = data['errors'];
    final errors = <DetectedRecitationError>[
      if (rawErrors is List)
        for (final item in rawErrors.whereType<Map>())
          DetectedRecitationError(
            surah: (item['surah'] as num?)?.toInt() ?? 1,
            ayah: (item['ayah'] as num?)?.toInt() ?? 1,
            wordIndex: (item['wordIndex'] as num?)?.toInt() ?? 0,
            summary: item['summary']?.toString() ?? '',
            timestamp: DateTime.fromMillisecondsSinceEpoch(
              (item['ts'] as num?)?.toInt() ??
                  DateTime.now().millisecondsSinceEpoch,
            ),
          ),
    ];

    _studentRecitations[studentId] = StudentRecitationState(
      isListening: data['isListening'] == true,
      isInitializing: data['isInitializing'] == true,
      statusMessage: data['statusMessage']?.toString(),
      errorMessage: data['errorMessage']?.toString(),
      highlights: highlights,
      errors: errors,
    );
    notifyListeners();
  }

  @override
  void dispose() {
    _studentTarteel?.removeListener(_syncStudentTarteelToTeacher);
    _studentTarteel?.dispose();
    _studentTarteel = null;
    _room?.removeListener(notifyListeners);
    _room = null;
    super.dispose();
  }
}
