import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';
import 'package:quran_meeting/features/quran/data/models/quran_note_model.dart';
import 'package:quran_meeting/features/quran/data/services/quran_notes_store.dart';
import 'package:quran_meeting/features/quran/data/services/quran_reciter_service.dart';
import 'package:quran_meeting/features/quran/data/services/quran_tarteel_service.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/mushaf_glass_chrome.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/natlu_mushaf_frame.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/quran_note_editor_dialog.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/quran_surah_picker_dialog.dart';

/// Personal Mushaf in the Home Navigation:
/// - Displays all saved notes (teacher feedback + personal notes)
/// - Supports offline recitation checking via `quran_tarteel`
/// - Includes an Ayah-by-Ayah Quran Reciter audio player (`QuranReciterService`)
class PersonalMushafView extends StatefulWidget {
  const PersonalMushafView({super.key});

  @override
  State<PersonalMushafView> createState() => _PersonalMushafViewState();
}

class _PersonalMushafViewState extends State<PersonalMushafView> {
  final QuranNotesStore _store = QuranNotesStore.instance;
  final QuranTarteelService _tarteel = QuranTarteelService();
  final QuranReciterService _reciter = QuranReciterService();
  PageController? _pageController;

  int _currentPage = 1;
  bool _isTajweed = true;
  bool _showChrome = true;
  double _initProgress = 0;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onChanged);
    _tarteel.addListener(_onChanged);
    _reciter.addListener(_onReciterChanged);
    _init();
  }

  Future<void> _init() async {
    await _store.ensureQcfReady(
      onProgress: (p) {
        if (mounted) setState(() => _initProgress = p);
      },
    );
    if (!mounted) return;
    _currentPage = _store.lastReadPage;
    _pageController = PageController(initialPage: _currentPage - 1);
    unawaited(_tarteel.prefetchModel());
    setState(() {});
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _onReciterChanged() {
    if (!mounted) return;
    if (_reciter.isPlaying && _store.isQcfReady) {
      final p = getPageNumber(_reciter.currentSurah, _reciter.currentAyah);
      if (p != _currentPage && _pageController?.hasClients == true) {
        _pageController!.jumpToPage(p - 1);
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    _store.removeListener(_onChanged);
    _tarteel.removeListener(_onChanged);
    _reciter.removeListener(_onReciterChanged);
    _tarteel.dispose();
    _reciter.dispose();
    _pageController?.dispose();
    super.dispose();
  }

  (int surah, int ayah) _firstAyahOnPage(int page) {
    final sections = getPageData(page);
    if (sections.isEmpty) return (1, 1);
    final first = sections.first as Map;
    return (
      (first['sora'] as num? ?? first['surah'] as num? ?? 1).toInt(),
      (first['start'] as num? ?? 1).toInt(),
    );
  }

  Future<void> _toggleOfflineRecitation() async {
    if (_tarteel.isListening) {
      await _tarteel.stopListening();
      return;
    }

    final (surah, ayah) = _firstAyahOnPage(_currentPage);
    final ok = await _tarteel.startListening(surah: surah, ayah: ayah);
    if (!ok && mounted) {
      final msg = _tarteel.errorMessage ?? _tarteel.statusMessage;
      if (msg != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    }
  }

  Future<void> _openNoteDialog({
    required int surah,
    required int ayah,
    int? wordIndex,
    String? wordText,
  }) async {
    final page = getPageNumber(surah, ayah);
    final existing = _store
        .notesForVerse(surah, ayah)
        .where(
          (n) => wordIndex == null
              ? !n.isWord
              : (n.wordIndex == wordIndex || !n.isWord),
        )
        .firstOrNull;
    final aiError = wordIndex != null
        ? _tarteel.errorForWord(surah, ayah, wordIndex)?.summary
        : _tarteel.latestErrorForAyah(surah, ayah)?.summary;

    final res = await showDialog<QuranNoteEditorResult>(
      context: context,
      builder: (_) => QuranNoteEditorDialog(
        surah: surah,
        ayah: ayah,
        page: page,
        wordIndex: wordIndex,
        wordText: wordText,
        existingNote: existing,
        detectedErrorTag: aiError,
      ),
    );

    if (res == null) return;
    if (res.deletedNoteId != null) {
      await _store.deleteNote(res.deletedNoteId!);
    } else if (res.savedNote != null) {
      await _store.addOrUpdateNote(res.savedNote!);
    }
  }

  Future<void> _openSavedNotesSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _SavedNotesSheet(
        store: _store,
        onJumpToNote: (note) {
          Navigator.pop(ctx);
          _pageController?.jumpToPage(note.page - 1);
        },
      ),
    );
  }

  Future<void> _openReciterPicker() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'اختر القارئ',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            for (final r in QuranReciterService.reciters)
              ListTile(
                leading: Icon(
                  _reciter.selectedReciter.id == r.id
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: Theme.of(ctx).colorScheme.primary,
                ),
                title: Text(r.nameAr),
                subtitle: Text(r.nameEn),
                onTap: () {
                  _reciter.selectReciter(r);
                  Navigator.pop(ctx);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    if (!_store.isQcfReady || _pageController == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(
                value: _initProgress > 0 && _initProgress < 1
                    ? _initProgress
                    : null,
              ),
              const SizedBox(height: 14),
              const Text('جاري تجهيز المصحف الشريف...'),
            ],
          ),
        ),
      );
    }

    final isBookmarked = _store.bookmarkedPages.contains(_currentPage);
    final notesCount = _store.notes.length;
    final (firstSurah, firstAyah) = _firstAyahOnPage(_currentPage);

    final verseHighlights = <HighlightVerse>[
      ..._store.verseHighlights(),
      if (_reciter.isPlaying)
        HighlightVerse(
          surah: _reciter.currentSurah,
          verseNumber: _reciter.currentAyah,
          page: getPageNumber(_reciter.currentSurah, _reciter.currentAyah),
          color: colorScheme.primary.withValues(alpha: 0.22),
        ),
    ];

    final wordHighlights = <WordHighlight>[
      ..._tarteel.liveWordHighlights,
      ..._store.wordHighlights(),
    ];

    return Stack(
      children: [
        Positioned.fill(
          child: NatluMushafViewport(
            isTwoPage: false,
            backdropColor: isDark
                ? const Color(0xFF090B0F)
                : const Color(0xFFEBE4D4),
            child: NatluMushafShell(
              child: Column(
                children: [
                  NatluMushafTheme.buildPageHeader(context, _currentPage),
                  Expanded(
                    child: QuranPageView(
                      pageController: _pageController!,
                      isDarkMode: isDark,
                      isTajweed: _isTajweed,
                      pageBackgroundColor: NatluMushafTheme.paperColor(isDark),
                      highlights: verseHighlights,
                      wordHighlights: wordHighlights,
                      onPageChanged: (page) {
                        setState(() => _currentPage = page);
                        unawaited(_store.setLastReadPage(page));
                        if (_tarteel.isListening) {
                          final (s, a) = _firstAyahOnPage(page);
                          _tarteel.setTargetAyah(s, a);
                        }
                      },
                      onWordTap: (surah, verse, wordIndex, word) {
                        unawaited(
                          _openNoteDialog(
                            surah: surah,
                            ayah: verse,
                            wordIndex: wordIndex,
                            wordText: word,
                          ),
                        );
                      },
                      onVerseTap: (surah, verse) {
                        unawaited(_openNoteDialog(surah: surah, ayah: verse));
                      },
                    ),
                  ),
                  NatluMushafTheme.buildPageFooter(context, _currentPage),
                ],
              ),
            ),
          ),
        ),

        // Floating Translucent Glass Top Bar
        Positioned(
          top: 10,
          left: 12,
          right: 12,
          child: MushafFloatingChromeSlot(
            visible: _showChrome,
            fromTop: true,
            maxWidth: 740,
            child: MushafGlassPill(
              borderRadius: 24,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.menu_book_rounded, size: 17),
                      label: Text(
                        'سورة ${getSurahNameArabic(firstSurah)} • ص $_currentPage',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      shape: const StadiumBorder(),
                      onPressed: () async {
                        final target = await showQuranSurahPagePicker(
                          context,
                          currentPage: _currentPage,
                        );
                        if (target != null) {
                          _pageController?.jumpToPage(target - 1);
                        }
                      },
                    ),
                    const SizedBox(width: 6),
                    FilterChip(
                      avatar: Icon(
                        _tarteel.isListening
                            ? Icons.stop_rounded
                            : Icons.mic_rounded,
                        size: 17,
                        color: _tarteel.isListening ? Colors.red : null,
                      ),
                      label: Text(
                        _tarteel.isListening ? 'إيقاف التسميع' : 'تسميع',
                      ),
                      shape: const StadiumBorder(),
                      selected: _tarteel.isListening,
                      onSelected: (_) => unawaited(_toggleOfflineRecitation()),
                    ),
                    const SizedBox(width: 6),
                    ActionChip(
                      avatar: const Icon(Icons.sticky_note_2_outlined, size: 17),
                      label: Text('الملاحظات ($notesCount)'),
                      shape: const StadiumBorder(),
                      onPressed: _openSavedNotesSheet,
                    ),
                    const SizedBox(width: 4),
                    const MushafGlassDivider(),
                    MushafGlassIconButton(
                      tooltip: 'ألوان التجويد',
                      isActive: _isTajweed,
                      onPressed: () => setState(() => _isTajweed = !_isTajweed),
                      icon: _isTajweed
                          ? Icons.palette_rounded
                          : Icons.palette_outlined,
                    ),
                    MushafGlassIconButton(
                      tooltip: isBookmarked ? 'إزالة العلامة' : 'حفظ علامة',
                      isActive: isBookmarked,
                      onPressed: () => _store.toggleBookmark(_currentPage),
                      icon: isBookmarked
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                    ),
                    MushafGlassIconButton(
                      tooltip: 'إخفاء الشريطين',
                      onPressed: () => setState(() => _showChrome = false),
                      icon: Icons.keyboard_arrow_up_rounded,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        if (_tarteel.isInitializing && _tarteel.downloadProgress > 0)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(value: _tarteel.downloadProgress),
          ),

        // Floating Translucent Glass Reciter Dock
        Positioned(
          bottom: 12,
          left: 12,
          right: 12,
          child: MushafFloatingChromeSlot(
            visible: _showChrome,
            fromTop: false,
            maxWidth: 560,
            child: MushafGlassPill(
              borderRadius: 30,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: _openReciterPicker,
                      borderRadius: BorderRadius.circular(14),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.headphones_rounded,
                              size: 18,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _reciter.selectedReciter.nameAr,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const Icon(Icons.arrow_drop_down_rounded, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'الآية السابقة',
                    visualDensity: VisualDensity.compact,
                    onPressed: _reciter.previousAyah,
                    icon: const Icon(Icons.skip_previous_rounded),
                  ),
                  IconButton.filled(
                    tooltip: _reciter.isPlaying ? 'إيقاف مؤقت' : 'استماع',
                    onPressed: _reciter.isLoading
                        ? null
                        : () => _reciter.togglePlayPause(
                            fallbackSurah: firstSurah,
                            fallbackAyah: firstAyah,
                          ),
                    icon: _reciter.isLoading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            _reciter.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                  ),
                  IconButton(
                    tooltip: 'الآية التالية',
                    visualDensity: VisualDensity.compact,
                    onPressed: _reciter.nextAyah,
                    icon: const Icon(Icons.skip_next_rounded),
                  ),
                ],
              ),
            ),
          ),
        ),

        if (!_showChrome)
          Positioned(
            top: 12,
            right: 16,
            child: MushafReopenChromeButton(
              onTap: () => setState(() => _showChrome = true),
            ),
          ),
      ],
    );
  }
}

class _SavedNotesSheet extends StatefulWidget {
  const _SavedNotesSheet({
    required this.store,
    required this.onJumpToNote,
  });

  final QuranNotesStore store;
  final ValueChanged<QuranNoteModel> onJumpToNote;

  @override
  State<_SavedNotesSheet> createState() => _SavedNotesSheetState();
}

class _SavedNotesSheetState extends State<_SavedNotesSheet> {
  String _filter = 'all'; // 'all' | 'teacher' | 'personal'

  @override
  Widget build(BuildContext context) {
    final notes = widget.store.notes.where((n) {
      if (_filter == 'teacher') return n.isFromTeacher;
      if (_filter == 'personal') return !n.isFromTeacher;
      return true;
    }).toList();

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.65,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'الملاحظات المحفوظة',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('الكل'),
                    selected: _filter == 'all',
                    onSelected: (_) => setState(() => _filter = 'all'),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('المعلم'),
                    selected: _filter == 'teacher',
                    onSelected: (_) => setState(() => _filter = 'teacher'),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('شخصي'),
                    selected: _filter == 'personal',
                    onSelected: (_) => setState(() => _filter = 'personal'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: notes.isEmpty
                  ? const Center(
                      child: Text('لا توجد ملاحظات محفوظة حتى الآن'),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: notes.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, idx) {
                        final n = notes[idx];
                        return ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: n.color.withValues(alpha: 0.45),
                            ),
                          ),
                          tileColor: n.color.withValues(alpha: 0.08),
                          leading: CircleAvatar(
                            backgroundColor: n.color,
                            radius: 14,
                            child: Icon(
                              n.isFromTeacher
                                  ? Icons.school_rounded
                                  : Icons.bookmark_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                          title: Text(
                            'سورة ${getSurahNameArabic(n.surah)} • آية ${n.ayah}'
                            '${n.isWord && n.wordText != null ? " (${n.wordText})" : ""}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(n.noteText),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline_rounded),
                            onPressed: () async {
                              await widget.store.deleteNote(n.id);
                              if (mounted) setState(() {});
                            },
                          ),
                          onTap: () => widget.onJumpToNote(n),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

