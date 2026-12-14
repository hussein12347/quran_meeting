import 'dart:async';

import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:quran_meeting/features/meeting/data/models/mushaf_stroke.dart';
import 'package:quran_meeting/features/quran/data/models/quran_note_model.dart';

/// P2P [RoomExtension] that synchronizes:
/// 1. Teacher Mushaf notes (`note_upsert`, `note_delete`) -> saved on students.
/// 2. Live Interactive Mushaf explanation (`mushaf_state`, `draw_stroke`,
///    `draw_erase`, `draw_clear`) -> rendered live on all students' screens.
final class MeetingMushafExtension extends RoomExtension {
  MeetingMushafExtension({
    required this.isHost,
    required this.selfId,
    required this.onNoteUpsert,
    required this.onNoteDelete,
    required this.onStudentNotesRequested,
    required this.onStudentNotesReceived,
    required this.onBoardStateChanged,
    required this.onPeerTwoPageCapabilityChanged,
    required this.onPeerLeft,
    required this.onStrokeAdded,
    required this.onStrokeRemoved,
    required this.onPageCleared,
    required this.onSnapshotRequested,
    this.onRecitationStartRequested,
    this.onRecitationStopRequested,
    this.onRecitationClearRequested,
    this.onRecitationSyncReceived,
  });

  final bool isHost;
  final String selfId;
  final void Function(QuranNoteModel note) onNoteUpsert;
  final void Function(String noteId) onNoteDelete;
  final List<QuranNoteModel> Function() onStudentNotesRequested;
  final void Function(String studentId, List<QuranNoteModel> notes)
  onStudentNotesReceived;
  final void Function({
    required bool isOpen,
    required int page,
    bool? twoPage,
  })
  onBoardStateChanged;
  final void Function(String peerId, bool canTwoPage)
  onPeerTwoPageCapabilityChanged;
  final void Function(String peerId) onPeerLeft;
  final void Function(MushafStroke stroke) onStrokeAdded;
  final void Function(String strokeId) onStrokeRemoved;
  final void Function(int page) onPageCleared;
  final Map<String, dynamic> Function()? onSnapshotRequested;
  final void Function({
    required String teacherId,
    required int surah,
    required int ayah,
  })? onRecitationStartRequested;
  final void Function()? onRecitationStopRequested;
  final void Function()? onRecitationClearRequested;
  final void Function(String studentId, Map<String, dynamic> data)?
  onRecitationSyncReceived;

  ExtensionContext? _ctx;

  @override
  String get id => 'quran_meeting_mushaf';

  @override
  void attach(ExtensionContext context) {
    _ctx = context;
  }

  @override
  void onMessage(ExtensionMessage message) {
    final data = message.data;
    if (data is! Map) return;
    final payload = Map<String, dynamic>.from(data);

    switch (payload['t']?.toString()) {
      case 'note_upsert':
        final rawNote = payload['note'];
        if (rawNote is Map) {
          final note = QuranNoteModel.fromJson(
            Map<String, dynamic>.from(rawNote),
          ).copyWith(isFromTeacher: true);
          onNoteUpsert(note);
        }
      case 'note_delete':
        final noteId = payload['id']?.toString();
        if (noteId != null && noteId.isNotEmpty) {
          onNoteDelete(noteId);
        }
      case 'request_student_notes':
        if (!isHost) {
          final notes = onStudentNotesRequested();
          final ctx = _ctx;
          if (ctx != null) {
            unawaited(() async {
              try {
                await ctx.send(
                  'student_notes_sync',
                  {
                    't': 'student_notes_sync',
                    'studentId': selfId,
                    'notes': notes.map((n) => n.toJson()).toList(),
                  },
                  to: message.senderId,
                );
              } catch (_) {}
            }());
          }
        }
      case 'student_notes_sync':
        final studentId = payload['studentId']?.toString() ?? message.senderId;
        final rawNotes = payload['notes'];
        if (rawNotes is List) {
          final parsed = rawNotes
              .whereType<Map>()
              .map(
                (m) => QuranNoteModel.fromJson(Map<String, dynamic>.from(m)),
              )
              .toList(growable: false);
          onStudentNotesReceived(studentId, parsed);
        }
      case 'mushaf_state':
        final isOpen = payload['open'] == true;
        final page = (payload['page'] as num?)?.toInt() ?? 1;
        final twoPage = payload['twoPage'] is bool
            ? payload['twoPage'] as bool
            : null;
        onBoardStateChanged(isOpen: isOpen, page: page, twoPage: twoPage);
      case 'mushaf_capability':
        final peerId = payload['peerId']?.toString() ?? message.senderId;
        final canTwoPage = payload['canTwoPage'] == true;
        onPeerTwoPageCapabilityChanged(peerId, canTwoPage);
      case 'draw_stroke':
        final rawStroke = payload['stroke'];
        if (rawStroke is Map) {
          onStrokeAdded(
            MushafStroke.fromJson(Map<String, dynamic>.from(rawStroke)),
          );
        }
      case 'draw_erase':
        final strokeId = payload['id']?.toString();
        if (strokeId != null && strokeId.isNotEmpty) {
          onStrokeRemoved(strokeId);
        }
      case 'draw_clear':
        final page = (payload['page'] as num?)?.toInt() ?? 1;
        onPageCleared(page);
      case 'snapshot':
        final isOpen = payload['open'] == true;
        final page = (payload['page'] as num?)?.toInt() ?? 1;
        final twoPage = payload['twoPage'] is bool
            ? payload['twoPage'] as bool
            : null;
        onBoardStateChanged(isOpen: isOpen, page: page, twoPage: twoPage);
        final rawStrokes = payload['strokes'];
        if (rawStrokes is List) {
          for (final item in rawStrokes.whereType<Map>()) {
            onStrokeAdded(
              MushafStroke.fromJson(Map<String, dynamic>.from(item)),
            );
          }
        }
      case 'recitation_start':
        if (!isHost) {
          final surah = (payload['surah'] as num?)?.toInt() ?? 1;
          final ayah = (payload['ayah'] as num?)?.toInt() ?? 1;
          onRecitationStartRequested?.call(
            teacherId: message.senderId,
            surah: surah,
            ayah: ayah,
          );
        }
      case 'recitation_stop':
        if (!isHost) {
          onRecitationStopRequested?.call();
        }
      case 'recitation_clear':
        if (!isHost) {
          onRecitationClearRequested?.call();
        }
      case 'recitation_sync':
        if (isHost) {
          final studentId =
              payload['studentId']?.toString() ?? message.senderId;
          onRecitationSyncReceived?.call(studentId, payload);
        }
    }
  }

  @override
  void onParticipantJoined(ParticipantInfo participant) {
    if (!isHost) return;
    final snapshot = onSnapshotRequested?.call();
    final ctx = _ctx;
    if (snapshot == null || ctx == null) return;
    unawaited(() async {
      try {
        await ctx.send(
          'snapshot',
          {'t': 'snapshot', ...snapshot},
          to: participant.id,
        );
      } catch (_) {}
    }());
  }

  @override
  void onParticipantLeft(ParticipantInfo participant) {
    onPeerLeft(participant.id);
  }

  @override
  void detach() {
    _ctx = null;
  }

  Future<void> sendTwoPageCapability(bool canTwoPage) async {
    final ctx = _ctx;
    if (ctx == null) return;
    await ctx.send('mushaf_capability', {
      't': 'mushaf_capability',
      'peerId': selfId,
      'canTwoPage': canTwoPage,
    });
  }

  Future<void> requestStudentNotes(String studentId) async {
    final ctx = _ctx;
    if (ctx == null) return;
    await ctx.send(
      'request_student_notes',
      {'t': 'request_student_notes'},
      to: studentId,
    );
  }

  Future<void> broadcastNoteUpsert(QuranNoteModel note, {String? to}) async {
    final ctx = _ctx;
    if (ctx == null) return;
    await ctx.send(
      'note_upsert',
      {'t': 'note_upsert', 'note': note.toJson()},
      to: to,
    );
  }

  Future<void> broadcastNoteDelete(String noteId, {String? to}) async {
    final ctx = _ctx;
    if (ctx == null) return;
    await ctx.send(
      'note_delete',
      {'t': 'note_delete', 'id': noteId},
      to: to,
    );
  }

  Future<void> broadcastBoardState({
    required bool isOpen,
    required int page,
    required bool twoPage,
  }) async {
    final ctx = _ctx;
    if (ctx == null) return;
    await ctx.send('mushaf_state', {
      't': 'mushaf_state',
      'open': isOpen,
      'page': page,
      'twoPage': twoPage,
    });
  }

  Future<void> broadcastStroke(MushafStroke stroke) async {
    final ctx = _ctx;
    if (ctx == null) return;
    await ctx.send('draw_stroke', {
      't': 'draw_stroke',
      'stroke': stroke.toJson(),
    });
  }

  Future<void> broadcastEraseStroke(String strokeId) async {
    final ctx = _ctx;
    if (ctx == null) return;
    await ctx.send('draw_erase', {'t': 'draw_erase', 'id': strokeId});
  }

  Future<void> broadcastClearPage(int page) async {
    final ctx = _ctx;
    if (ctx == null) return;
    await ctx.send('draw_clear', {'t': 'draw_clear', 'page': page});
  }

  Future<void> sendRecitationStart({
    required String studentId,
    required int surah,
    required int ayah,
  }) async {
    final ctx = _ctx;
    if (ctx == null) return;
    await ctx.send(
      'recitation_start',
      {'t': 'recitation_start', 'surah': surah, 'ayah': ayah},
      to: studentId,
    );
  }

  Future<void> sendRecitationStop({required String studentId}) async {
    final ctx = _ctx;
    if (ctx == null) return;
    await ctx.send('recitation_stop', {'t': 'recitation_stop'}, to: studentId);
  }

  Future<void> sendRecitationClear({required String studentId}) async {
    final ctx = _ctx;
    if (ctx == null) return;
    await ctx.send(
      'recitation_clear',
      {'t': 'recitation_clear'},
      to: studentId,
    );
  }

  Future<void> sendRecitationSync(
    Map<String, dynamic> syncPayload, {
    String? to,
  }) async {
    final ctx = _ctx;
    if (ctx == null) return;
    await ctx.send(
      'recitation_sync',
      {'t': 'recitation_sync', 'studentId': selfId, ...syncPayload},
      to: to,
    );
  }
}
