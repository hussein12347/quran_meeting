import 'package:flutter/material.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';
import 'package:quran_meeting/features/meeting/data/models/mushaf_stroke.dart';
import 'package:quran_meeting/features/quran/data/services/quran_notes_store.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/mushaf_drawing_canvas.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/mushaf_glass_chrome.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/natlu_mushaf_frame.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/quran_surah_picker_dialog.dart';
import 'package:quran_meeting/meeting/meeting_controller.dart';
import 'package:quran_meeting/meeting/meeting_session.dart';

/// Synchronized Interactive Mushaf Board shown inside a live meeting.
/// - Host (Teacher) gets Pen, Highlighter, Eraser, Undo, Clear & Page Turn controls.
/// - Students see the exact page & strokes live in real time.
class InteractiveMushafBoard extends StatefulWidget {
  const InteractiveMushafBoard({
    super.key,
    required this.controller,
    required this.session,
  });

  final MeetingController controller;
  final MeetingSession session;

  @override
  State<InteractiveMushafBoard> createState() => _InteractiveMushafBoardState();
}

class _InteractiveMushafBoardState extends State<InteractiveMushafBoard> {
  late final PageController _pageController;
  MushafDrawTool _tool = MushafDrawTool.pen;
  Color _color = const Color(0xFFEF4444);
  bool _isTajweed = true;
  bool _showChrome = true;

  static const _palette = [
    Color(0xFFEF4444),
    Color(0xFFF59E0B),
    Color(0xFF3B82F6),
    Color(0xFF10B981),
    Color(0xFF111827),
  ];

  @override
  void initState() {
    super.initState();
    QuranNotesStore.instance.ensureQcfReady();
    _pageController = PageController(
      initialPage: (widget.session.mushafPage - 1).clamp(0, totalPagesCount - 1),
    );
  }

  @override
  void didUpdateWidget(covariant InteractiveMushafBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.session.room.isHost &&
        oldWidget.session.mushafPage != widget.session.mushafPage &&
        _pageController.hasClients) {
      _pageController.animateToPage(
        (widget.session.mushafPage - 1).clamp(0, totalPagesCount - 1),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    final clamped = page.clamp(1, totalPagesCount);
    if (_pageController.hasClients) {
      _pageController.jumpToPage(clamped - 1);
    }
    widget.controller.setInteractiveMushaf(isOpen: true, page: clamped);
  }

  void _stepPage(int delta, bool isTwoPageActive) {
    final page = widget.session.mushafPage;
    if (isTwoPageActive) {
      final spreadStart = ((page - 1) ~/ 2) * 2 + 1;
      _goToPage((spreadStart + delta * 2).clamp(1, totalPagesCount));
    } else {
      _goToPage((page + delta).clamp(1, totalPagesCount));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isHost = widget.session.room.isHost;
    final page = widget.session.mushafPage;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isFullScreen = widget.controller.isMushafFullScreen;
    final selfCanTwoPage = MediaQuery.sizeOf(context).width >= 820;
    final canUseTwoPage =
        selfCanTwoPage && widget.session.allStudentsSupportTwoPage;
    final isTwoPage = canUseTwoPage && widget.session.isMushafTwoPage;

    if (!isHost) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.controller.reportSelfTwoPageCapability(selfCanTwoPage);
        }
      });
    }

    return Stack(
      children: [
        // Full-bleed Open-Book Mushaf Stage underneath
        Positioned.fill(
          child: ListenableBuilder(
            listenable: QuranNotesStore.instance,
            builder: (context, _) {
              if (!QuranNotesStore.instance.isQcfReady) {
                return Container(
                  color: const Color(0xFF0E1014),
                  child: const Center(child: CircularProgressIndicator()),
                );
              }
              final mushafShell = NatluMushafShell(
                isTwoPage: isTwoPage,
                child: Column(
                  children: [
                    NatluMushafTheme.buildPageHeader(
                      context,
                      page,
                      isTwoPage: isTwoPage,
                    ),
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          IgnorePointer(
                            ignoring: true,
                            child: Directionality(
                              textDirection: TextDirection.rtl,
                              child: QuranPageView(
                                pageController: _pageController,
                                isDarkMode: isDark,
                                isTajweed: _isTajweed,
                                enableTwoPageLayout: isTwoPage,
                                pageBackgroundColor:
                                    NatluMushafTheme.paperColor(isDark),
                                highlights: QuranNotesStore.instance
                                    .verseHighlights(),
                                wordHighlights: QuranNotesStore.instance
                                    .wordHighlights(),
                                onPageChanged: isHost
                                    ? (newPage) => widget.controller
                                          .setInteractiveMushaf(
                                            isOpen: true,
                                            page: newPage,
                                          )
                                    : null,
                              ),
                            ),
                          ),
                          MushafDrawingCanvas(
                            page: page,
                            strokes: widget.session.mushafStrokes,
                            isInteractive: isHost,
                            activeTool: _tool,
                            activeColor: _color,
                            onStrokeCompleted:
                                widget.controller.addMushafStroke,
                            onStrokeErased:
                                widget.controller.eraseMushafStroke,
                          ),
                        ],
                      ),
                    ),
                    NatluMushafTheme.buildPageFooter(
                      context,
                      page,
                      isTwoPage: isTwoPage,
                    ),
                  ],
                ),
              );

              return NatluMushafViewport(
                isTwoPage: isTwoPage,
                backdropColor: const Color(0xFF0E1014),
                child: isTwoPage
                    ? mushafShell
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final maxW = constraints.maxWidth;
                          final maxH = constraints.maxHeight;
                          if (maxW <= 0 || maxH <= 0) {
                            return const SizedBox.shrink();
                          }
                          final pageW = (maxH * 0.68).clamp(0.0, maxW);
                          return Center(
                            child: SizedBox(
                              width: pageW,
                              height: maxH,
                              child: mushafShell,
                            ),
                          );
                        },
                      ),
              );
            },
          ),
        ),

        // Floating Curved Translucent Top Bar
        Positioned(
          top: 10,
          left: 12,
          right: 12,
          child: MushafFloatingChromeSlot(
            visible: _showChrome,
            fromTop: true,
            maxWidth: 820,
            child: MushafGlassPill(
              borderRadius: 24,
              forceDark: true,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Row(
                children: [
                  Icon(
                    Icons.menu_book_rounded,
                    color: colorScheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isHost
                          ? 'الشرح التفاعلي • ص ${NatluMushafTheme.toArabicDigits(page)}'
                          : 'المعلم يشرح • ص ${NatluMushafTheme.toArabicDigits(page)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  if (isHost && canUseTwoPage)
                    IconButton(
                      tooltip: isTwoPage ? 'عرض صفحة واحدة' : 'عرض صفحتين',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => widget.controller.setInteractiveMushaf(
                        isOpen: true,
                        twoPage: !isTwoPage,
                      ),
                      icon: Icon(
                        isTwoPage
                            ? Icons.chrome_reader_mode_rounded
                            : Icons.stay_current_portrait_rounded,
                        color: colorScheme.primary,
                        size: 20,
                      ),
                    ),
                  IconButton(
                    tooltip: 'ألوان التجويد',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _isTajweed = !_isTajweed),
                    icon: Icon(
                      _isTajweed
                          ? Icons.palette_rounded
                          : Icons.palette_outlined,
                      color: _isTajweed ? colorScheme.primary : Colors.white70,
                      size: 20,
                    ),
                  ),
                  IconButton(
                    tooltip: isFullScreen ? 'تصغير' : 'ملء الشاشة',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.controller.toggleMushafFullScreen,
                    icon: Icon(
                      isFullScreen
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  if (isHost) ...[
                    IconButton(
                      tooltip: 'السورة / الصفحة',
                      visualDensity: VisualDensity.compact,
                      onPressed: () async {
                        final target = await showQuranSurahPagePicker(
                          context,
                          currentPage: page,
                        );
                        if (target != null) _goToPage(target);
                      },
                      icon: const Icon(
                        Icons.search_rounded,
                        color: Colors.white70,
                        size: 20,
                      ),
                    ),
                    IconButton(
                      tooltip: 'الصفحة السابقة',
                      visualDensity: VisualDensity.compact,
                      onPressed: page > 1 ? () => _stepPage(-1, isTwoPage) : null,
                      icon: const Icon(
                        Icons.chevron_right_rounded,
                        color: Colors.white,
                      ),
                    ),
                    IconButton(
                      tooltip: 'الصفحة التالية',
                      visualDensity: VisualDensity.compact,
                      onPressed: page < totalPagesCount
                          ? () => _stepPage(1, isTwoPage)
                          : null,
                      icon: const Icon(
                        Icons.chevron_left_rounded,
                        color: Colors.white,
                      ),
                    ),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                      ),
                      onPressed: () =>
                          widget.controller.setInteractiveMushaf(isOpen: false),
                      icon: const Icon(Icons.close_rounded, size: 16),
                      label: const Text('إنهاء'),
                    ),
                  ],
                  IconButton(
                    tooltip: 'إخفاء الأشرطة',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _showChrome = false),
                    icon: const Icon(
                      Icons.keyboard_arrow_up_rounded,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Floating Curved Translucent Drawing Tools Dock (Host only)
        if (isHost)
          Positioned(
            bottom: 12,
            left: 12,
            right: 12,
            child: MushafFloatingChromeSlot(
              visible: _showChrome,
              fromTop: false,
              maxWidth: 700,
              child: MushafGlassPill(
                borderRadius: 28,
                forceDark: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ToolChip(
                        icon: Icons.edit_rounded,
                        label: 'قلم',
                        selected: _tool == MushafDrawTool.pen,
                        onTap: () => setState(() => _tool = MushafDrawTool.pen),
                      ),
                      const SizedBox(width: 6),
                      _ToolChip(
                        icon: Icons.highlight_rounded,
                        label: 'تظليل',
                        selected: _tool == MushafDrawTool.highlighter,
                        onTap: () => setState(
                          () => _tool = MushafDrawTool.highlighter,
                        ),
                      ),
                      const SizedBox(width: 6),
                      _ToolChip(
                        icon: Icons.cleaning_services_rounded,
                        label: 'أستيكة',
                        selected: _tool == MushafDrawTool.eraser,
                        onTap: () =>
                            setState(() => _tool = MushafDrawTool.eraser),
                      ),
                      const SizedBox(width: 12),
                      for (final c in _palette) ...[
                        GestureDetector(
                          onTap: () => setState(() => _color = c),
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _color.toARGB32() == c.toARGB32()
                                    ? Colors.white
                                    : Colors.white24,
                                width: 2.2,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'تراجع',
                        visualDensity: VisualDensity.compact,
                        onPressed: () =>
                            widget.controller.undoLastMushafStroke(page),
                        icon: const Icon(
                          Icons.undo_rounded,
                          color: Colors.white70,
                          size: 20,
                        ),
                      ),
                      IconButton(
                        tooltip: 'مسح الصفحة',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => widget.controller.clearMushafPage(page),
                        icon: const Icon(
                          Icons.delete_sweep_rounded,
                          color: Colors.redAccent,
                          size: 20,
                        ),
                      ),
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
    );
  }
}

class _ToolChip extends StatelessWidget {
  const _ToolChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: 16,
        color: selected ? Colors.white : Colors.white70,
      ),
      label: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.white : Colors.white70,
          fontWeight: FontWeight.w600,
        ),
      ),
      selected: selected,
      selectedColor: colorScheme.primary,
      backgroundColor: const Color(0xFF252D3D),
      onSelected: (_) => onTap(),
    );
  }
}

