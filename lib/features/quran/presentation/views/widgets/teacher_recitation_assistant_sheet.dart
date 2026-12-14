import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';
import 'package:quran_meeting/core/widgets/app_svg_icon.dart';
import 'package:quran_meeting/features/quran/data/models/quran_note_model.dart';
import 'package:quran_meeting/features/quran/data/services/quran_notes_store.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/mushaf_glass_chrome.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/natlu_mushaf_frame.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/quran_note_editor_dialog.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/quran_surah_picker_dialog.dart';
import 'package:quran_meeting/meeting/quran_meeting_feature.dart';

/// Opens the Teacher Assistant menu floating over the meeting:
/// 1) Student Recitation Tracker + Word/Ayah Notes (floating overlay + fullscreen)
/// 2) Live Interactive Mushaf Explanation (Pen, Highlighter, Eraser synced to students)
Future<void> showTeacherAssistantMenu(
  BuildContext context,
  QuranMeetingFeature controller,
) async {
  await QuranNotesStore.instance.ensureQcfReady();
  if (!context.mounted) return;

  final choice = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: const Color(0xFF171C26),
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      final colorScheme = Theme.of(ctx).colorScheme;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: colorScheme.primary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: AppSvgIcon(
                        AppIcons.quranLogo,
                        size: 22,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'أدوات المعلم القرآنية',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'اختر الأداة المناسبة للجلسة الحالية',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _AssistantOptionTile(
                  icon: AppIcons.micOn,
                  accentColor: colorScheme.primary,
                  title: 'تتبع تسميع الطالب والملاحظات',
                  subtitle:
                      'متابعة التلاوة وتلوين الكلمة أو الآية وحفظ الملاحظات في مصحف الطلاب',
                  onTap: () => Navigator.pop(ctx, 'recitation'),
                ),
                const SizedBox(height: 10),
                _AssistantOptionTile(
                  icon: AppIcons.quranNav,
                  accentColor: const Color(0xFFF59E0B),
                  title: 'الشرح التفاعلي على المصحف',
                  subtitle:
                      'قلم وتظليل وأستيكة وتقليب الصفحات — يُعرض مباشرة عند جميع الطلاب',
                  onTap: () => Navigator.pop(ctx, 'board'),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  if (!context.mounted || choice == null) return;
  if (choice == 'board') {
    final currentPage = controller.mushafPage;
    await controller.setInteractiveMushaf(isOpen: true, page: currentPage);
  } else if (choice == 'recitation') {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'TeacherRecitationTracker',
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (dialogCtx, _, _) =>
          TeacherRecitationFloatingOverlay(controller: controller),
    );
  }
}

class _AssistantOptionTile extends StatelessWidget {
  const _AssistantOptionTile({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String icon;
  final Color accentColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF1F2633),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: AppSvgIcon(icon, size: 22, color: accentColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_left_rounded,
                color: Colors.white54,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Floating (and expandable to Full Screen) Teacher Recitation Tracker & Notes overlay.
class TeacherRecitationFloatingOverlay extends StatefulWidget {
  const TeacherRecitationFloatingOverlay({super.key, required this.controller});

  final QuranMeetingFeature controller;

  @override
  State<TeacherRecitationFloatingOverlay> createState() =>
      _TeacherRecitationFloatingOverlayState();
}

class _TeacherRecitationFloatingOverlayState
    extends State<TeacherRecitationFloatingOverlay> {
  late final PageController _pageController;
  int _currentPage = 1;
  bool _isTajweed = true;
  bool _isFullScreen = false;
  bool _showChrome = true;
  String? _selectedStudentId;
  DateTime? _lastWordTapAt;

  @override
  void initState() {
    super.initState();
    _currentPage = QuranNotesStore.instance.lastReadPage;
    _pageController = PageController(initialPage: _currentPage - 1);
    QuranNotesStore.instance.addListener(_onServiceChanged);
    widget.controller.addListener(_onServiceChanged);
    final students =
        widget.controller.participants
            .where((p) => !p.isSelf)
            .toList();
    if (students.isNotEmpty) {
      _selectedStudentId = students.first.id;
      unawaited(widget.controller.requestStudentNotes(_selectedStudentId!));
    }
  }

  void _onServiceChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    QuranNotesStore.instance.removeListener(_onServiceChanged);
    widget.controller.removeListener(_onServiceChanged);
    _pageController.dispose();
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

  String? _activeStudentId() {
    final students = widget.controller.participants
        .where((p) => !p.isSelf)
        .toList();
    if (students.isEmpty) return null;
    if (_selectedStudentId != null &&
        students.any((s) => s.id == _selectedStudentId)) {
      return _selectedStudentId;
    }
    return students.first.id;
  }

  Future<void> _toggleRecitationTracking() async {
    final studentId = _activeStudentId();
    if (studentId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('بانتظار انضمام طالب لبدء التسميع'),
          ),
        );
      }
      return;
    }
    if (_selectedStudentId != studentId) {
      setState(() => _selectedStudentId = studentId);
    }

    final recitation = widget.controller.recitationForStudent(studentId);
    if (recitation.isListening) {
      await widget.controller.stopStudentRecitation(studentId: studentId);
      return;
    }

    final (surah, ayah) = _firstAyahOnPage(_currentPage);
    await widget.controller.startStudentRecitation(
      studentId: studentId,
      surah: surah,
      ayah: ayah,
    );
  }

  List<QuranNoteModel> get _activeNotes {
    if (_selectedStudentId != null) {
      return widget.controller.notesForStudent(_selectedStudentId!);
    }
    return QuranNotesStore.instance.notes;
  }

  Future<void> _openNoteDialog({
    required int surah,
    required int ayah,
    int? wordIndex,
    String? wordText,
  }) async {
    final page = getPageNumber(surah, ayah);
    final existing = _activeNotes
        .where(
          (n) =>
              n.surah == surah &&
              n.ayah == ayah &&
              (wordIndex == null
                  ? !n.isWord
                  : (n.wordIndex == wordIndex || !n.isWord)),
        )
        .firstOrNull;

    final activeStudentId = _activeStudentId();
    final recitation = activeStudentId != null
        ? widget.controller.recitationForStudent(activeStudentId)
        : const StudentRecitationState();
    final detectedError = wordIndex != null
        ? recitation.errorForWord(surah, ayah, wordIndex)?.summary
        : recitation.latestErrorForAyah(surah, ayah)?.summary;

    final result = await showDialog<QuranNoteEditorResult>(
      context: context,
      builder: (_) => QuranNoteEditorDialog(
        surah: surah,
        ayah: ayah,
        page: page,
        wordIndex: wordIndex,
        wordText: wordText,
        existingNote: existing,
        detectedErrorTag: detectedError,
        authorName: widget.controller.meeting.title,
        isFromTeacher: true,
        meetingId: widget.controller.meeting.id,
      ),
    );

    if (result == null) return;
    if (result.deletedNoteId != null) {
      await widget.controller.deleteTeacherNote(
        result.deletedNoteId!,
        targetStudentId: _selectedStudentId,
      );
    } else if (result.savedNote != null) {
      await widget.controller.upsertTeacherNote(
        result.savedNote!,
        targetStudentId: _selectedStudentId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم حفظ الملاحظة وإرسالها لمصحف الطالب'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final students =
        widget.controller.participants
            .where((p) => !p.isSelf)
            .toList();
    final notesList = _activeNotes;

    final activeStudentId = _activeStudentId();
    final recitation = activeStudentId != null
        ? widget.controller.recitationForStudent(activeStudentId)
        : const StudentRecitationState();

    final combinedWordHighlights = <WordHighlight>[
      ...recitation.highlights,
      ...notesList.map((n) => n.toWordHighlight()).whereType<WordHighlight>(),
    ];
    final verseHighlights = notesList
        .map((n) => n.toVerseHighlight())
        .whereType<HighlightVerse>()
        .toList(growable: false);
    final pageNotes = notesList
        .where((n) => n.page == _currentPage)
        .toList(growable: false);
    final detectedErrors = recitation.errors;

    final panelWidth = _isFullScreen
        ? size.width
        : (size.width * 0.92).clamp(320.0, 1080.0);
    final panelHeight = _isFullScreen
        ? size.height
        : (size.height * 0.88).clamp(420.0, 860.0);
    final isTwoPage = panelWidth >= 820;

    return SafeArea(
      top: !_isFullScreen,
      bottom: !_isFullScreen,
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          width: panelWidth,
          height: panelHeight,
          decoration: BoxDecoration(
            color: const Color(0xFF131720),
            borderRadius: BorderRadius.circular(_isFullScreen ? 0 : 22),
            border: _isFullScreen
                ? null
                : Border.all(color: Colors.white.withValues(alpha: 0.12)),
            boxShadow: _isFullScreen
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 28,
                      offset: const Offset(0, 12),
                    ),
                  ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: const Color(0xFF0E1014),
            child: Stack(
              children: [
                // Full-bleed Open-Book Mushaf Stage underneath
                Positioned.fill(
                  child: NatluMushafViewport(
                    isTwoPage: isTwoPage,
                    backdropColor: const Color(0xFF0E1014),
                    child: NatluMushafShell(
                      isTwoPage: isTwoPage,
                      child: Column(
                        children: [
                          NatluMushafTheme.buildPageHeader(
                            context,
                            _currentPage,
                            isTwoPage: isTwoPage,
                          ),
                          Expanded(
                            child: ScrollConfiguration(
                              behavior: const MushafScrollBehavior(),
                              child: Directionality(
                                textDirection: TextDirection.rtl,
                                child: QuranPageView(
                                  pageController: _pageController,
                                  isDarkMode: isDark,
                                  isTajweed: _isTajweed,
                                  enableTwoPageLayout: isTwoPage,
                                  forceFitSinglePage: true,
                                  pageBackgroundColor:
                                      NatluMushafTheme.paperColor(isDark),
                                  highlights: verseHighlights,
                                  wordHighlights: combinedWordHighlights,
                                  onPageChanged: (page) {
                                    setState(() => _currentPage = page);
                                  },
                                  onWordTap: (surah, verse, wordIndex, word) {
                                    _lastWordTapAt = DateTime.now();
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
                                    final last = _lastWordTapAt;
                                    if (last != null &&
                                        DateTime.now()
                                                .difference(last)
                                                .inMilliseconds <
                                            120) {
                                      return;
                                    }
                                    unawaited(
                                      _openNoteDialog(surah: surah, ayah: verse),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                          NatluMushafTheme.buildPageFooter(
                            context,
                            _currentPage,
                            isTwoPage: isTwoPage,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Floating Curved Translucent Top Bar + Tracking Strip
                Positioned(
                  top: 10,
                  left: 12,
                  right: 12,
                  child: MushafFloatingChromeSlot(
                    visible: _showChrome,
                    fromTop: true,
                    maxWidth: 880,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MushafGlassPill(
                          borderRadius: 24,
                          forceDark: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          child: Row(
                            children: [
                              AppSvgIcon(
                                AppIcons.quranLogo,
                                size: 20,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'متابعة التسميع • ص ${NatluMushafTheme.toArabicDigits(_currentPage)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'الصفحة السابقة',
                                visualDensity: VisualDensity.compact,
                                onPressed: _currentPage > 1
                                    ? () {
                                        final step = isTwoPage ? 2 : 1;
                                        final target = (_currentPage - step)
                                            .clamp(1, totalPagesCount);
                                        _pageController.jumpToPage(target - 1);
                                      }
                                    : null,
                                icon: const Icon(
                                  Icons.chevron_right_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                              IconButton(
                                tooltip: 'الصفحة التالية',
                                visualDensity: VisualDensity.compact,
                                onPressed: _currentPage < totalPagesCount
                                    ? () {
                                        final step = isTwoPage ? 2 : 1;
                                        final target = (_currentPage + step)
                                            .clamp(1, totalPagesCount);
                                        _pageController.jumpToPage(target - 1);
                                      }
                                    : null,
                                icon: const Icon(
                                  Icons.chevron_left_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                              IconButton(
                                tooltip: 'ألوان التجويد',
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    setState(() => _isTajweed = !_isTajweed),
                                icon: Icon(
                                  _isTajweed
                                      ? Icons.palette_rounded
                                      : Icons.palette_outlined,
                                  color: _isTajweed
                                      ? colorScheme.primary
                                      : Colors.white70,
                                  size: 20,
                                ),
                              ),
                              IconButton(
                                tooltip: 'الانتقال إلى سورة / صفحة',
                                visualDensity: VisualDensity.compact,
                                onPressed: () async {
                                  final target = await showQuranSurahPagePicker(
                                    context,
                                    currentPage: _currentPage,
                                  );
                                  if (target != null && mounted) {
                                    _pageController.jumpToPage(target - 1);
                                  }
                                },
                                icon: const Icon(
                                  Icons.menu_book_rounded,
                                  color: Colors.white70,
                                  size: 20,
                                ),
                              ),
                              IconButton(
                                tooltip: _isFullScreen
                                    ? 'تصغير النافذة'
                                    : 'ملء الشاشة',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => setState(
                                  () => _isFullScreen = !_isFullScreen,
                                ),
                                icon: Icon(
                                  _isFullScreen
                                      ? Icons.fullscreen_exit_rounded
                                      : Icons.fullscreen_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                              IconButton(
                                tooltip: 'إخفاء الأشرطة',
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    setState(() => _showChrome = false),
                                icon: const Icon(
                                  Icons.keyboard_arrow_up_rounded,
                                  color: Colors.white70,
                                  size: 20,
                                ),
                              ),
                              IconButton(
                                tooltip: 'إغلاق',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: Colors.white70,
                                  size: 20,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        MushafGlassPill(
                          borderRadius: 22,
                          forceDark: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FilledButton.icon(
                                  onPressed: recitation.isInitializing
                                      ? null
                                      : _toggleRecitationTracking,
                                  style: FilledButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    backgroundColor: recitation.isListening
                                        ? const Color(0xFFDC2626)
                                        : colorScheme.primary,
                                    foregroundColor: Colors.white,
                                  ),
                                  icon: AppSvgIcon(
                                    recitation.isListening
                                        ? AppIcons.micOff
                                        : AppIcons.micOn,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                  label: Text(
                                    recitation.isListening
                                        ? 'إيقاف التتبع'
                                        : 'بدء التسميع',
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.14),
                                    ),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<String?>(
                                      value:
                                          students.any(
                                            (s) => s.id == _selectedStudentId,
                                          )
                                          ? _selectedStudentId
                                          : null,
                                      dropdownColor: const Color(0xFF1A202C),
                                      isDense: true,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                      iconEnabledColor: Colors.white70,
                                      hint: const Text(
                                        'كل الطلاب',
                                        style: TextStyle(color: Colors.white70),
                                      ),
                                      items: [
                                        const DropdownMenuItem<String?>(
                                          value: null,
                                          child: Text('كل الطلاب'),
                                        ),
                                        for (final p in students)
                                          DropdownMenuItem<String?>(
                                            value: p.id,
                                            child: Text(
                                              p.displayName
                                                          ?.trim()
                                                          .isNotEmpty ==
                                                      true
                                                  ? p.displayName!
                                                  : p.id.substring(0, 6),
                                            ),
                                          ),
                                      ],
                                      onChanged: (studentId) {
                                        setState(
                                          () => _selectedStudentId = studentId,
                                        );
                                        if (studentId != null) {
                                          unawaited(
                                            widget.controller
                                                .requestStudentNotes(studentId),
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                ),
                                if (recitation.errorMessage != null ||
                                    recitation.statusMessage != null) ...[
                                  const SizedBox(width: 10),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 260,
                                    ),
                                    child: Text(
                                      recitation.errorMessage ??
                                          recitation.statusMessage!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: recitation.errorMessage != null
                                            ? const Color(0xFFFCA5A5)
                                            : Colors.white70,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                                if (detectedErrors.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  TextButton.icon(
                                    onPressed: activeStudentId == null
                                        ? null
                                        : () => widget.controller
                                            .clearStudentRecitation(
                                              studentId: activeStudentId,
                                            ),
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 16,
                                      color: Colors.white70,
                                    ),
                                    label: Text(
                                      'مسح (${detectedErrors.length})',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Floating Bottom Notes & Errors Strip
                if (pageNotes.isNotEmpty || detectedErrors.isNotEmpty)
                  Positioned(
                    bottom: 12,
                    left: 12,
                    right: 12,
                    child: MushafFloatingChromeSlot(
                      visible: _showChrome,
                      fromTop: false,
                      maxWidth: 880,
                      child: MushafGlassPill(
                        borderRadius: 22,
                        forceDark: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: SizedBox(
                          height: pageNotes.isNotEmpty ? 74 : 40,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              for (final err in detectedErrors) ...[
                                ActionChip(
                                  backgroundColor:
                                      Colors.amber.withValues(alpha: 0.16),
                                  side: BorderSide(
                                    color: Colors.amber.withValues(alpha: 0.45),
                                  ),
                                  avatar: const Icon(
                                    Icons.error_outline_rounded,
                                    size: 16,
                                    color: Colors.amber,
                                  ),
                                  label: Text(
                                    '${getSurahNameArabic(err.surah)} ${err.ayah}: ${err.summary}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.white,
                                    ),
                                  ),
                                  onPressed: () => _openNoteDialog(
                                    surah: err.surah,
                                    ayah: err.ayah,
                                    wordIndex: err.wordIndex,
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              for (final n in pageNotes) ...[
                                InkWell(
                                  onTap: () => _openNoteDialog(
                                    surah: n.surah,
                                    ayah: n.ayah,
                                    wordIndex: n.wordIndex,
                                    wordText: n.wordText,
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                  child: Container(
                                    width: 200,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: n.color.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: n.color.withValues(alpha: 0.55),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '${getSurahNameArabic(n.surah)} (${n.ayah}) ${n.isWord ? "• كلمة" : "• آية"}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 11.5,
                                            color: n.color,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          n.noteText,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                if (!_showChrome)
                  Positioned(
                    top: 12,
                    right: 16,
                    child: MushafReopenChromeButton(
                      forceDark: true,
                      onTap: () => setState(() => _showChrome = true),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
