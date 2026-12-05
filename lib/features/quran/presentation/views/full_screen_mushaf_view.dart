import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';
import 'package:quran_meeting/features/quran/data/models/quran_note_model.dart';
import 'package:quran_meeting/features/quran/data/services/quran_notes_store.dart';
import 'package:quran_meeting/features/quran/data/services/quran_reciter_service.dart';
import 'package:quran_meeting/features/quran/data/services/quran_tarteel_service.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/ayah_tafsir_sheet.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/mushaf_glass_chrome.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/natlu_mushaf_frame.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/quran_note_editor_dialog.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/quran_surah_picker_dialog.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/surah_recitation_downloads_sheet.dart';
import 'package:recite_quran/recite_quran.dart' as rq;
import 'package:shared_preferences/shared_preferences.dart';

/// Full-screen Mushaf reader opening directly on the last read page,
/// featuring Natlu's complete suite (excluding Majlis):
/// - 4 curated Madani paper themes (Cream, Sepia, Sage, Night) + 3D book-spine
/// - Hifz masking mode (blurs/veils verses until recited)
/// - Offline `recite_quran` tracking with speed & strictness settings
/// - Ayah-by-Ayah Reciter player with speed & repeat loop
/// - Ayah Tafsir, Copy, Share & Saved Teacher/Personal Notes
class FullScreenMushafView extends StatefulWidget {
  const FullScreenMushafView({
    super.key,
    this.initialPage,
    this.onBack,
    this.onFullScreenChanged,
  });

  final int? initialPage;
  final VoidCallback? onBack;
  final ValueChanged<bool>? onFullScreenChanged;

  @override
  State<FullScreenMushafView> createState() => _FullScreenMushafViewState();
}

class _FullScreenMushafViewState extends State<FullScreenMushafView> {
  static const String _paperThemePrefsKey = 'mushaf_paper_theme_v1';

  final QuranNotesStore _store = QuranNotesStore.instance;
  final QuranTarteelService _tarteel = QuranTarteelService();
  final QuranReciterService _reciter = QuranReciterService();
  PageController? _pageController;

  int _currentPage = 1;
  double _initProgress = 0;
  bool _isTajweed = true;
  bool _isHifzMask = false;
  bool _twoPagePreferred = true;
  bool _showChrome = true;
  bool _isFullScreen = false;
  MushafPaperTheme? _paperTheme;
  (int surah, int ayah)? _selectedAyah;
  DateTime? _lastWordTapAt;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onChanged);
    _tarteel.addListener(_onChanged);
    _reciter.addListener(_onReciterChanged);
    unawaited(_initMushaf());
  }

  Future<void> _initMushaf() async {
    final prefs = await SharedPreferences.getInstance();
    final savedTheme = prefs.getString(_paperThemePrefsKey);
    if (savedTheme != null) {
      _paperTheme = MushafPaperTheme.values.cast<MushafPaperTheme?>().firstWhere(
        (t) => t?.name == savedTheme,
        orElse: () => null,
      );
    }

    await _store.ensureQcfReady(
      onProgress: (p) {
        if (mounted) setState(() => _initProgress = p);
      },
    );
    if (!mounted) return;
    _currentPage = (widget.initialPage ?? _store.lastReadPage).clamp(
      1,
      totalPagesCount,
    );
    _pageController = PageController(initialPage: _currentPage - 1);
    unawaited(_store.setLastReadPage(_currentPage));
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
    if (_isFullScreen && !kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    _store.removeListener(_onChanged);
    _tarteel.removeListener(_onChanged);
    _reciter.removeListener(_onReciterChanged);
    _tarteel.dispose();
    _reciter.dispose();
    _pageController?.dispose();
    super.dispose();
  }

  void _toggleFullScreen() {
    final next = !_isFullScreen;
    setState(() => _isFullScreen = next);
    widget.onFullScreenChanged?.call(next);
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          next ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        ),
      );
    }
  }

  Future<void> _openNatluAyahSheet(int surah, int ayah) async {
    setState(() => _selectedAyah = (surah, ayah));
    try {
      await showAyahActionsSheet(
        context,
        surah: surah,
        ayah: ayah,
        onPlayFromHere: () => unawaited(_reciter.playAyah(surah, ayah)),
        onReciteFromHere: () async {
          if (_tarteel.isListening) {
            _tarteel.setTargetAyah(surah, ayah);
          } else {
            await _toggleOfflineRecitation();
            if (_tarteel.isListening) {
              _tarteel.setTargetAyah(surah, ayah);
            }
          }
        },
        onAddNote: () => _openNoteDialog(surah: surah, ayah: ayah),
      );
    } finally {
      if (mounted) {
        setState(() => _selectedAyah = null);
      }
    }
  }

  MushafPaperTheme _effectivePaperTheme(BuildContext context) {
    if (_paperTheme != null) return _paperTheme!;
    return Theme.of(context).brightness == Brightness.dark
        ? MushafPaperTheme.night
        : MushafPaperTheme.cream;
  }

  Future<void> _setPaperTheme(MushafPaperTheme theme) async {
    setState(() => _paperTheme = theme);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_paperThemePrefsKey, theme.name);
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

  void _jumpToPage(int page) {
    final clamped = page.clamp(1, totalPagesCount);
    if (_pageController?.hasClients == true) {
      _pageController!.jumpToPage(clamped - 1);
    }
    setState(() => _currentPage = clamped);
    unawaited(_store.setLastReadPage(clamped));
  }

  void _stepPage(int delta, bool isTwoPageActive) {
    if (isTwoPageActive) {
      final currentSpreadStart = ((_currentPage - 1) ~/ 2) * 2 + 1;
      final target = (currentSpreadStart + delta * 2).clamp(1, totalPagesCount);
      _jumpToPage(target);
    } else {
      _jumpToPage((_currentPage + delta).clamp(1, totalPagesCount));
    }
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

  Future<void> _openDisplayAndRecitationSettings() async {
    final currentPaper = _effectivePaperTheme(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final theme = Theme.of(ctx);
          final colorScheme = theme.colorScheme;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'مظهر المصحف وضبط التسميع',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'لون ورق المصحف',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final p in MushafPaperTheme.values) ...[
                          Expanded(
                            child: InkWell(
                              onTap: () {
                                _setPaperTheme(p);
                                setSheetState(() {});
                              },
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: p.paperColor,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color:
                                        (_paperTheme ?? currentPaper) == p
                                        ? colorScheme.primary
                                        : p.outerFrame,
                                    width:
                                        (_paperTheme ?? currentPaper) == p
                                        ? 2.5
                                        : 1.2,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    p.labelAr,
                                    style: TextStyle(
                                      color: p.mutedInk,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (p != MushafPaperTheme.values.last)
                            const SizedBox(width: 8),
                        ],
                      ],
                    ),
                    const SizedBox(height: 16),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'وضع الحفظ (إخفاء الكلمات للتسميع)',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text(
                        'يُخفي النص أثناء المراجعة وتُكشف الكلمات عند نطقها',
                      ),
                      value: _isHifzMask,
                      onChanged: (v) {
                        setState(() => _isHifzMask = v);
                        setSheetState(() {});
                      },
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'سرعة التلاوة (التحقيق / التدوير / الحدر)',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<rq.RecitationSpeed>(
                      segments: const [
                        ButtonSegment(
                          value: rq.RecitationSpeed.slow,
                          label: Text('تحقيق'),
                        ),
                        ButtonSegment(
                          value: rq.RecitationSpeed.normal,
                          label: Text('تدوير'),
                        ),
                        ButtonSegment(
                          value: rq.RecitationSpeed.fast,
                          label: Text('حدر'),
                        ),
                      ],
                      selected: {_tarteel.speed},
                      onSelectionChanged: (s) {
                        _tarteel.updateTrackerSettings(speed: s.first);
                        setSheetState(() {});
                      },
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'دقة التصحيح',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<rq.MatchingStrictness>(
                      segments: const [
                        ButtonSegment(
                          value: rq.MatchingStrictness.easy,
                          label: Text('ميسر'),
                        ),
                        ButtonSegment(
                          value: rq.MatchingStrictness.normal,
                          label: Text('متوسط'),
                        ),
                        ButtonSegment(
                          value: rq.MatchingStrictness.hard,
                          label: Text('دقيق'),
                        ),
                      ],
                      selected: {_tarteel.strictness},
                      onSelectionChanged: (s) {
                        _tarteel.updateTrackerSettings(strictness: s.first);
                        setSheetState(() {});
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openSavedNotesSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _MushafSavedNotesSheet(
        store: _store,
        onJumpToNote: (note) {
          Navigator.pop(ctx);
          _jumpToPage(note.page);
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

  List<HighlightVerse> _buildHifzMaskHighlights(
    MushafPaperTheme paper,
    int page,
  ) {
    final result = <HighlightVerse>[];
    final pagesToMask = _twoPagePreferred && MediaQuery.sizeOf(context).width >= 820
        ? [
            ((page - 1) ~/ 2) * 2 + 1,
            if ((((page - 1) ~/ 2) * 2 + 2) <= totalPagesCount)
              ((page - 1) ~/ 2) * 2 + 2,
          ]
        : [page];
    for (final p in pagesToMask) {
      for (final sec in getPageData(p)) {
        final map = sec as Map;
        final sora =
            (map['sora'] as num? ?? map['surah'] as num? ?? 1).toInt();
        final start = (map['start'] as num? ?? 1).toInt();
        final end = (map['end'] as num? ?? start).toInt();
        for (var v = start; v <= end; v++) {
          result.add(
            HighlightVerse(
              surah: sora,
              verseNumber: v,
              page: p,
              color: paper.mutedInk.withValues(alpha: 0.16),
            ),
          );
        }
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final paper = _effectivePaperTheme(context);

    if (!_store.isQcfReady || _pageController == null) {
      return Scaffold(
        backgroundColor: paper.paperColor,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(
                value: _initProgress > 0 && _initProgress < 1
                    ? _initProgress
                    : null,
              ),
              const SizedBox(height: 14),
              Text(
                'جاري فتح المصحف الشريف...',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      );
    }

    final screenWidth = MediaQuery.sizeOf(context).width;
    final canShowTwoPages = screenWidth >= 820;
    final isTwoPageActive = canShowTwoPages && _twoPagePreferred;

    final isBookmarked = _store.bookmarkedPages.contains(_currentPage);
    final (firstSurah, firstAyah) = _firstAyahOnPage(_currentPage);

    final verseHighlights = <HighlightVerse>[
      if (_isHifzMask) ..._buildHifzMaskHighlights(paper, _currentPage),
      ..._store.verseHighlights(),
      if (_reciter.isPlaying)
        HighlightVerse(
          surah: _reciter.currentSurah,
          verseNumber: _reciter.currentAyah,
          page: getPageNumber(_reciter.currentSurah, _reciter.currentAyah),
          color: colorScheme.primary.withValues(alpha: 0.22),
        ),
      if (_selectedAyah != null)
        HighlightVerse(
          surah: _selectedAyah!.$1,
          verseNumber: _selectedAyah!.$2,
          page: getPageNumber(_selectedAyah!.$1, _selectedAyah!.$2),
          color: colorScheme.primary.withValues(alpha: 0.18),
        ),
    ];

    final wordHighlights = <WordHighlight>[
      ..._tarteel.liveWordHighlights,
      ..._store.wordHighlights(),
    ];

    final repeatLabel = _reciter.repeatCount == 0
        ? '∞'
        : '${_reciter.repeatCount}x';

    return Scaffold(
      backgroundColor: paper.isDark
          ? const Color(0xFF090B0F)
          : const Color(0xFFEBE4D4),
      body: SafeArea(
        top: !_isFullScreen,
        bottom: !_isFullScreen,
        left: !_isFullScreen,
        right: !_isFullScreen,
        child: Stack(
          children: [
            // Full-bleed Open-Book Mushaf Stage underneath
            Positioned.fill(
              child: NatluMushafViewport(
                isTwoPage: isTwoPageActive,
                backdropColor: paper.isDark
                    ? const Color(0xFF090B0F)
                    : const Color(0xFFEBE4D4),
                child: NatluMushafShell(
                  isTwoPage: isTwoPageActive,
                  paperTheme: paper,
                  child: Column(
                    children: [
                      NatluMushafTheme.buildPageHeader(
                        context,
                        _currentPage,
                        isTwoPage: isTwoPageActive,
                        paperTheme: paper,
                      ),
                      Expanded(
                        child: ScrollConfiguration(
                          behavior: const MushafScrollBehavior(),
                          child: Directionality(
                            textDirection: TextDirection.rtl,
                            child: QuranPageView(
                              pageController: _pageController!,
                              isDarkMode: paper.isDark,
                              isTajweed: _isHifzMask ? false : _isTajweed,
                              ayahStyle: _isHifzMask
                                  ? const TextStyle(color: Colors.transparent)
                                  : null,
                              enableTwoPageLayout: isTwoPageActive,
                              pageBackgroundColor: paper.paperColor,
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
                                _lastWordTapAt = DateTime.now();
                                if (_tarteel.isListening) {
                                  unawaited(
                                    _openNoteDialog(
                                      surah: surah,
                                      ayah: verse,
                                      wordIndex: wordIndex,
                                      wordText: word,
                                    ),
                                  );
                                  return;
                                }
                                unawaited(_openNatluAyahSheet(surah, verse));
                              },
                              onVerseTap: (surah, verse) {
                                final last = _lastWordTapAt;
                                if (last != null &&
                                    DateTime.now()
                                            .difference(last)
                                            .inMilliseconds <
                                        150) {
                                  return;
                                }
                                unawaited(_openNatluAyahSheet(surah, verse));
                              },
                            ),
                          ),
                        ),
                      ),
                      NatluMushafTheme.buildPageFooter(
                        context,
                        _currentPage,
                        isTwoPage: isTwoPageActive,
                        paperTheme: paper,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Floating Curved Translucent Top Bar
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: MushafFloatingChromeSlot(
                visible: _showChrome,
                fromTop: true,
                maxWidth: 800,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isCompact = constraints.maxWidth < 580;
                    return MushafGlassPill(
                      borderRadius: 24,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      child: Row(
                        children: [
                          MushafGlassIconButton(
                            tooltip: 'رجوع',
                            isActive: true,
                            onPressed:
                                widget.onBack ??
                                () => Navigator.of(context).maybePop(),
                            icon: Icons.arrow_back_rounded,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: InkWell(
                              onTap: () async {
                                final target = await showQuranSurahPagePicker(
                                  context,
                                  currentPage: _currentPage,
                                );
                                if (target != null) _jumpToPage(target);
                              },
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.primary.withValues(
                                    alpha: 0.08,
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.menu_book_rounded,
                                      size: 16,
                                      color: colorScheme.primary,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        'سورة ${getSurahNameArabic(firstSurah)} • ص ${NatluMushafTheme.toArabicDigits(_currentPage)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w800,
                                              fontSize: isCompact ? 13.5 : 14.5,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    Icon(
                                      Icons.expand_more_rounded,
                                      size: 18,
                                      color: colorScheme.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const MushafGlassDivider(),
                          if (!isCompact) ...[
                            if (canShowTwoPages)
                              MushafGlassIconButton(
                                tooltip: isTwoPageActive
                                    ? 'عرض صفحة واحدة'
                                    : 'عرض صفحتين',
                                isActive: isTwoPageActive,
                                onPressed: () => setState(
                                  () => _twoPagePreferred = !_twoPagePreferred,
                                ),
                                icon: isTwoPageActive
                                    ? Icons.chrome_reader_mode_rounded
                                    : Icons.stay_current_portrait_rounded,
                              ),
                            MushafGlassIconButton(
                              tooltip: _isHifzMask
                                  ? 'إظهار النص'
                                  : 'وضع الحفظ',
                              isActive: _isHifzMask,
                              onPressed: () =>
                                  setState(() => _isHifzMask = !_isHifzMask),
                              icon: _isHifzMask
                                  ? Icons.visibility_off_rounded
                                  : Icons.visibility_outlined,
                            ),
                            MushafGlassIconButton(
                              tooltip: 'ألوان التجويد',
                              isActive: _isTajweed,
                              onPressed: () =>
                                  setState(() => _isTajweed = !_isTajweed),
                              icon: _isTajweed
                                  ? Icons.palette_rounded
                                  : Icons.palette_outlined,
                            ),
                            Tooltip(
                              message: 'الملاحظات (${_store.notes.length})',
                              child: InkWell(
                                onTap: _openSavedNotesSheet,
                                borderRadius: BorderRadius.circular(12),
                                child: SizedBox(
                                  width: 36,
                                  height: 36,
                                  child: Center(
                                    child: Badge(
                                      isLabelVisible: _store.notes.isNotEmpty,
                                      label: Text('${_store.notes.length}'),
                                      child: const Icon(
                                        Icons.sticky_note_2_outlined,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            MushafGlassIconButton(
                              tooltip: isBookmarked
                                  ? 'إزالة العلامة'
                                  : 'حفظ علامة',
                              isActive: isBookmarked,
                              onPressed: () =>
                                  _store.toggleBookmark(_currentPage),
                              icon: isBookmarked
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_border_rounded,
                            ),
                          ] else
                            PopupMenuButton<String>(
                              tooltip: 'خيارات إضافية',
                              icon: const Icon(Icons.more_horiz_rounded),
                              onSelected: (value) {
                                switch (value) {
                                  case 'two_page':
                                    setState(
                                      () => _twoPagePreferred =
                                          !_twoPagePreferred,
                                    );
                                  case 'hifz':
                                    setState(
                                      () => _isHifzMask = !_isHifzMask,
                                    );
                                  case 'tajweed':
                                    setState(() => _isTajweed = !_isTajweed);
                                  case 'notes':
                                    _openSavedNotesSheet();
                                  case 'bookmark':
                                    _store.toggleBookmark(_currentPage);
                                }
                              },
                              itemBuilder: (_) => [
                                if (canShowTwoPages)
                                  PopupMenuItem(
                                    value: 'two_page',
                                    child: Text(
                                      isTwoPageActive
                                          ? 'عرض صفحة واحدة'
                                          : 'عرض صفحتين',
                                    ),
                                  ),
                                PopupMenuItem(
                                  value: 'hifz',
                                  child: Text(
                                    _isHifzMask ? 'إظهار النص' : 'وضع الحفظ',
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'tajweed',
                                  child: Text(
                                    _isTajweed
                                        ? 'إيقاف ألوان التجويد'
                                        : 'تفعيل ألوان التجويد',
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'notes',
                                  child: Text(
                                    'الملاحظات (${_store.notes.length})',
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'bookmark',
                                  child: Text(
                                    isBookmarked
                                        ? 'إزالة العلامة'
                                        : 'حفظ علامة',
                                  ),
                                ),
                              ],
                            ),
                          MushafGlassIconButton(
                            tooltip: 'المظهر وضبط التسميع',
                            onPressed: _openDisplayAndRecitationSettings,
                            icon: Icons.tune_rounded,
                          ),
                          const MushafGlassDivider(),
                          MushafGlassIconButton(
                            tooltip: _isFullScreen
                                ? 'الخروج من ملء الشاشة'
                                : 'ملء الشاشة',
                            isActive: _isFullScreen,
                            onPressed: _toggleFullScreen,
                            icon: _isFullScreen
                                ? Icons.fullscreen_exit_rounded
                                : Icons.fullscreen_rounded,
                          ),
                          MushafGlassIconButton(
                            tooltip: 'إخفاء الشريطين',
                            onPressed: () =>
                                setState(() => _showChrome = false),
                            icon: Icons.keyboard_arrow_up_rounded,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),

            // Floating Curved Translucent Bottom Dock
            Positioned(
              bottom: 14,
              left: 12,
              right: 12,
              child: MushafFloatingChromeSlot(
                visible: _showChrome,
                fromTop: false,
                maxWidth: 740,
                child: MushafGlassPill(
                  borderRadius: 32,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MushafGlassIconButton(
                          tooltip: 'الصفحة السابقة',
                          onPressed: _currentPage > 1
                              ? () => _stepPage(-1, isTwoPageActive)
                              : null,
                          icon: Icons.chevron_right_rounded,
                          size: 22,
                        ),
                        MushafGlassIconButton(
                          tooltip: 'الصفحة التالية',
                          onPressed: _currentPage < totalPagesCount
                              ? () => _stepPage(1, isTwoPageActive)
                              : null,
                          icon: Icons.chevron_left_rounded,
                          size: 22,
                        ),
                        const MushafGlassDivider(),
                        Material(
                          color: (_tarteel.isListening
                                  ? Colors.red
                                  : colorScheme.primary)
                              .withValues(alpha: 0.14),
                          shape: StadiumBorder(
                            side: BorderSide(
                              color: (_tarteel.isListening
                                      ? Colors.red
                                      : colorScheme.primary)
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                          child: InkWell(
                            onTap: () => unawaited(_toggleOfflineRecitation()),
                            customBorder: const StadiumBorder(),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _tarteel.isListening
                                        ? Icons.stop_rounded
                                        : Icons.mic_rounded,
                                    size: 17,
                                    color: _tarteel.isListening
                                        ? Colors.red
                                        : colorScheme.primary,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    _tarteel.isListening ? 'إيقاف' : 'تسميع',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: _tarteel.isListening
                                          ? Colors.red
                                          : colorScheme.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const MushafGlassDivider(),
                        InkWell(
                          onTap: _openReciterPicker,
                          borderRadius: BorderRadius.circular(14),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.headphones_rounded,
                                  size: 17,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _reciter.selectedReciter.nameAr,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        if (_reciter.isDownloadingSurah(firstSurah))
                          Tooltip(
                            message: 'جاري تنزيل السورة...',
                            child: SizedBox(
                              width: 34,
                              height: 34,
                              child: Padding(
                                padding: const EdgeInsets.all(7),
                                child: CircularProgressIndicator(
                                  value: _reciter.downloadProgressFor(
                                    firstSurah,
                                  ),
                                  strokeWidth: 2.2,
                                ),
                              ),
                            ),
                          )
                        else
                          MushafGlassIconButton(
                            tooltip: _reciter.isSurahDownloaded(firstSurah)
                                ? 'إدارة تنزيل السور (السورة محملة)'
                                : 'تنزيل تلاوة السور',
                            isActive: _reciter.isSurahDownloaded(firstSurah),
                            onPressed: () => unawaited(
                              showSurahRecitationDownloadsSheet(
                                context,
                                reciterService: _reciter,
                                currentSurah: firstSurah,
                              ),
                            ),
                            icon: _reciter.isSurahDownloaded(firstSurah)
                                ? Icons.download_done_rounded
                                : Icons.download_rounded,
                          ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: _reciter.cycleRepeatCount,
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.primary.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'تكرار $repeatLabel',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: colorScheme.primary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        PopupMenuButton<double>(
                          tooltip: 'سرعة القارئ',
                          initialValue: _reciter.playbackSpeed,
                          onSelected: _reciter.setPlaybackSpeed,
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 0.75, child: Text('0.75x')),
                            PopupMenuItem(value: 1.0, child: Text('1.0x')),
                            PopupMenuItem(value: 1.25, child: Text('1.25x')),
                            PopupMenuItem(value: 1.5, child: Text('1.5x')),
                          ],
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.primary.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${_reciter.playbackSpeed}x',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: colorScheme.primary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        MushafGlassIconButton(
                          tooltip: 'الآية السابقة',
                          onPressed: _reciter.previousAyah,
                          icon: Icons.skip_previous_rounded,
                        ),
                        const SizedBox(width: 2),
                        Tooltip(
                          message: _reciter.isPlaying ? 'إيقاف' : 'استماع',
                          child: Material(
                            color: colorScheme.primary,
                            shape: const CircleBorder(),
                            elevation: 3,
                            shadowColor:
                                colorScheme.primary.withValues(alpha: 0.45),
                            child: InkWell(
                              onTap: _reciter.isLoading
                                  ? null
                                  : () => _reciter.togglePlayPause(
                                      fallbackSurah: firstSurah,
                                      fallbackAyah: firstAyah,
                                    ),
                              customBorder: const CircleBorder(),
                              child: SizedBox(
                                width: 40,
                                height: 40,
                                child: Center(
                                  child: _reciter.isLoading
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
                                          color: Colors.white,
                                          size: 22,
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        MushafGlassIconButton(
                          tooltip: 'الآية التالية',
                          onPressed: _reciter.nextAyah,
                          icon: Icons.skip_next_rounded,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Compact bottom-centered glass capsule when bars are hidden
            // (never overlaps the top header or first line of Quran text).
            if (!_showChrome)
              Positioned(
                bottom: 10,
                left: 0,
                right: 0,
                child: Center(
                  child: MushafGlassPill(
                    borderRadius: 22,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: () => setState(() => _showChrome = true),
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
                                  Icons.keyboard_arrow_up_rounded,
                                  size: 18,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'الأدوات',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const MushafGlassDivider(),
                        MushafGlassIconButton(
                          tooltip: _isFullScreen
                              ? 'الخروج من ملء الشاشة'
                              : 'ملء الشاشة',
                          isActive: _isFullScreen,
                          size: 18,
                          onPressed: _toggleFullScreen,
                          icon: _isFullScreen
                              ? Icons.fullscreen_exit_rounded
                              : Icons.fullscreen_rounded,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MushafSavedNotesSheet extends StatefulWidget {
  const _MushafSavedNotesSheet({
    required this.store,
    required this.onJumpToNote,
  });

  final QuranNotesStore store;
  final ValueChanged<QuranNoteModel> onJumpToNote;

  @override
  State<_MushafSavedNotesSheet> createState() => _MushafSavedNotesSheetState();
}

class _MushafSavedNotesSheetState extends State<_MushafSavedNotesSheet> {
  String _filter = 'all';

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
