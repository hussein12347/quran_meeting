import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:p2p_rooms/meeting_ui.dart';
import 'package:p2p_rooms/p2p_rooms.dart' hide MeetingSession;
import 'package:quran_meeting/features/meeting/data/models/mushaf_stroke.dart';
import 'package:quran_meeting/features/meeting/data/services/meeting_mushaf_extension.dart';
import 'package:quran_meeting/features/quran/data/models/quran_note_model.dart';
import 'package:quran_meeting/features/quran/data/services/quran_notes_store.dart';
import 'package:quran_meeting/schedule/models/scheduled_meeting.dart';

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
  final Map<String, bool> _peerTwoPageSupport = {};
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
        notifyListeners();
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

  @override
  void dispose() {
    _room?.removeListener(notifyListeners);
    _room = null;
    super.dispose();
  }
}
