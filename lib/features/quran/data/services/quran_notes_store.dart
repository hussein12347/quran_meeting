import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';
import 'package:quran_meeting/features/quran/data/models/quran_note_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persistent local store for Mushaf notes (from teachers & personal study),
/// bookmarks, and last-read page.
class QuranNotesStore extends ChangeNotifier {
  QuranNotesStore._();
  static final QuranNotesStore instance = QuranNotesStore._();

  static const String _notesKey = 'quran_saved_notes_v1';
  static const String _bookmarksKey = 'quran_bookmarks_v1';
  static const String _lastPageKey = 'quran_last_page_v1';

  final List<QuranNoteModel> _notes = [];
  final Set<int> _bookmarkedPages = <int>{};
  int _lastReadPage = 1;
  bool _loaded = false;
  bool _qcfInitialized = false;
  Future<void>? _initFuture;

  List<QuranNoteModel> get notes => List<QuranNoteModel>.unmodifiable(_notes);
  Set<int> get bookmarkedPages => Set<int>.unmodifiable(_bookmarkedPages);
  int get lastReadPage => _lastReadPage;
  bool get isQcfReady => _qcfInitialized && QcfQuranPlus.isReady;

  Future<void> ensureQcfReady({void Function(double progress)? onProgress}) {
    if (isQcfReady) return Future<void>.value();
    _initFuture ??= _initQcfAndStore(onProgress: onProgress).whenComplete(() {
      _initFuture = null;
    });
    return _initFuture!;
  }

  Future<void> _initQcfAndStore({
    void Function(double progress)? onProgress,
  }) async {
    await load();
    if (!QcfQuranPlus.isReady) {
      await QcfQuranPlus.init(onProgress: onProgress, loadFonts: true);
    }
    _qcfInitialized = true;
    notifyListeners();
  }

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();

    final rawNotes = prefs.getString(_notesKey);
    if (rawNotes != null && rawNotes.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawNotes);
        if (decoded is List) {
          _notes
            ..clear()
            ..addAll(
              decoded
                  .whereType<Map>()
                  .map(
                    (m) => QuranNoteModel.fromJson(
                      Map<String, dynamic>.from(m),
                    ),
                  ),
            );
          _notes.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        }
      } catch (_) {}
    }

    final rawBookmarks = prefs.getStringList(_bookmarksKey);
    if (rawBookmarks != null) {
      _bookmarkedPages
        ..clear()
        ..addAll(rawBookmarks.map(int.tryParse).whereType<int>());
    }

    _lastReadPage = (prefs.getInt(_lastPageKey) ?? 1).clamp(1, totalPagesCount);
    _loaded = true;
    notifyListeners();
  }

  Future<void> addOrUpdateNote(QuranNoteModel note) async {
    await load();
    final idx = _notes.indexWhere((n) => n.id == note.id);
    if (idx >= 0) {
      _notes[idx] = note;
    } else {
      _notes.insert(0, note);
    }
    await _persistNotes();
    notifyListeners();
  }

  Future<void> deleteNote(String id) async {
    await load();
    _notes.removeWhere((n) => n.id == id);
    await _persistNotes();
    notifyListeners();
  }

  List<QuranNoteModel> notesForPage(int page) =>
      _notes.where((n) => n.page == page).toList(growable: false);

  List<QuranNoteModel> notesForVerse(int surah, int ayah) => _notes
      .where((n) => n.surah == surah && n.ayah == ayah)
      .toList(growable: false);

  List<HighlightVerse> verseHighlights({String? onlyMeetingId}) {
    return _notes
        .where((n) => onlyMeetingId == null || n.meetingId == onlyMeetingId)
        .map((n) => n.toVerseHighlight())
        .whereType<HighlightVerse>()
        .toList(growable: false);
  }

  List<WordHighlight> wordHighlights({String? onlyMeetingId}) {
    return _notes
        .where((n) => onlyMeetingId == null || n.meetingId == onlyMeetingId)
        .map((n) => n.toWordHighlight())
        .whereType<WordHighlight>()
        .toList(growable: false);
  }

  Future<void> toggleBookmark(int page) async {
    await load();
    if (!_bookmarkedPages.add(page)) {
      _bookmarkedPages.remove(page);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _bookmarksKey,
      _bookmarkedPages.map((p) => '$p').toList(),
    );
    notifyListeners();
  }

  Future<void> setLastReadPage(int page) async {
    _lastReadPage = page.clamp(1, totalPagesCount);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastPageKey, _lastReadPage);
  }

  Future<void> _persistNotes() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _notesKey,
      jsonEncode(_notes.map((n) => n.toJson()).toList()),
    );
  }
}

