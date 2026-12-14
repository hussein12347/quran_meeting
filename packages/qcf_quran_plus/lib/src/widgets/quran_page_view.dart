import 'dart:async';

import 'ayah_marker.dart';
import 'letter_highlight.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/page_ink_store.dart';
import 'package:flutter/scheduler.dart';

import '../engine/page_model.dart';
import '../engine/style_layers.dart';
import '../models/highlight_verse.dart';
import '../models/highlight_word.dart';
import '../models/quran_page.dart';
import '../services/highlight_index.dart';
import '../services/parsed_quran_data.dart';
import '../services/quran_repository.dart';
import '../utils/quran_text_styles.dart';
import 'basmallah_widget.dart';
import 'quran_line.dart';
import 'surah_header_widget.dart';

/// Renders the mushaf as a swipeable sequence of pages, in a single-page or
/// side-by-side two-page layout.
///
/// Features:
/// * Per-verse highlights via [highlights], per-word highlights via
///   [wordHighlights], resolved through the engine's layered style stack.
/// * Word tap, verse tap and verse long-press callbacks.
/// * Custom surah header, basmallah and page header builders, optional
///   [topBar] / [bottomBar].
/// * Tajweed coloring and dark-mode rendering.
/// * Automatic switch to a two-page layout on wide screens.
/// * Deferred construction of newly appearing pages while the user is
///   actively swiping ([deferNewPages], [deferDelay]).
///
/// Page tables are loaded on demand from their page files: a page that is
/// not cached yet renders empty for a frame while its file loads, and the
/// pages around the visible one are warmed ahead.
///
/// Requires [QuranRepository.ensureLoaded] (or `QcfQuranPlus.init`) to have
/// completed; until then it renders empty.
class QuranPageView extends StatefulWidget {
  /// External controller over the single-page index (0 = page 1).
  final PageController pageController;

  /// Called with the 1-based page number when the visible page changes.
  final void Function(int pageNumber)? onPageChanged;

  /// Verse-level highlights (active audio verse, bookmarks, ...).
  final List<HighlightVerse> highlights;

  /// Word-level highlights.
  final List<WordHighlight> wordHighlights;

  /// Called when a word is tapped: `(surah, verse, wordIndex, word)`.
  final void Function(int surah, int verse, int wordIndex, String word)?
      onWordTap;

  /// Called when a verse is tapped: `(surah, verse)`.
  final void Function(int surah, int verse)? onVerseTap;

  /// Called when a verse is long-pressed: `(surah, verse, details)`.
  final void Function(int surah, int verse, LongPressStartDetails details)?
      onLongPress;

  /// Total number of pages. Defaults to 604.
  final int quranPagesCount;

  /// Optional widget rendered above every page.
  final Widget? topBar;

  /// Optional widget rendered below every page.
  final Widget? bottomBar;

  /// Custom surah header builder; receives the surah number.
  final Widget Function(BuildContext context, int surahNumber)?
      surahHeaderBuilder;

  /// Custom basmallah builder; receives the surah number.
  final Widget Function(BuildContext context, int surahNumber)?
      basmallahBuilder;

  /// Custom page header builder; receives the 1-based page number.
  final Widget Function(BuildContext context, int pageNumber)?
      pageHeaderBuilder;

  /// Whether dark mode is active. (Required, so the choice is explicit.)
  final bool isDarkMode;

  /// Optional override for the ayah text style. Prefer leaving this `null`
  /// so the package can pick the right QCF family per page and mode.
  final TextStyle? ayahStyle;

  /// Optional background color behind the pages.
  final Color? pageBackgroundColor;

  /// Colour of the ayah-end medallion (light mode, and dark mode when
  /// [ayahMarkerDarkColor] is null). Null keeps the default green.
  final Color? ayahMarkerColor;

  /// Colour of the ayah-end medallion in dark mode.
  final Color? ayahMarkerDarkColor;

  /// Replaces the ayah-end medallion with your own widget. See
  /// [AyahMarkerTheme].
  final AyahMarkerBuilder? ayahMarkerBuilder;

  /// Letters to highlight, drawn the way the quran-engine colours a single
  /// letter of its letter layer. See [LetterHighlight].
  final List<LetterHighlight> letterHighlights;

  /// Called when a letter is tapped: surah, ayah, 0-based word, 0-based
  /// letter, the letter's character.
  final LetterTapCallback? onLetterTap;

  /// Whether to render with tajweed coloring.
  final bool isTajweed;

  /// Whether a side-by-side two-page layout is allowed on wide screens
  /// (available width >= 750 logical pixels).
  final bool enableTwoPageLayout;

  /// Forces single-page layout to scale and fit all 15 lines within the
  /// available height (even in landscape/desktop) instead of scrolling.
  final bool forceFitSinglePage;

  /// Whether pages that appear during an active swipe stay lightweight until
  /// the scroll settles. Can be toggled at runtime.
  final bool deferNewPages;

  /// How long after scrolling stops before deferred pages are built. A new
  /// swipe cancels the pending build. Only used when [deferNewPages] is on.
  final Duration deferDelay;

  /// Creates a [QuranPageView].
  const QuranPageView({
    super.key,
    required this.pageController,
    this.onPageChanged,
    required this.highlights,
    this.wordHighlights = const [],
    this.onWordTap,
    this.onVerseTap,
    this.onLongPress,
    this.quranPagesCount = 604,
    this.topBar,
    this.bottomBar,
    this.surahHeaderBuilder,
    this.basmallahBuilder,
    this.pageHeaderBuilder,
    this.ayahStyle,
    this.pageBackgroundColor,
    this.isTajweed = true,
    required this.isDarkMode,
    this.enableTwoPageLayout = true,
    this.forceFitSinglePage = false,
    this.deferNewPages = true,
    this.deferDelay = const Duration(milliseconds: 50),
    this.ayahMarkerColor,
    this.ayahMarkerDarkColor,
    this.ayahMarkerBuilder,
    this.letterHighlights = const [],
    this.onLetterTap,
  });

  @override
  State<QuranPageView> createState() => _QuranPageViewState();
}

class _QuranPageViewState extends State<QuranPageView> {
  final MemoizedWordHighlightIndex _wordHighlightIndexer =
      MemoizedWordHighlightIndex();
  final MemoizedBookmarkIndex _bookmarkIndexer = MemoizedBookmarkIndex();

  late WordHighlightIndex _wordHighlightIndex;
  late BookmarkIndex _bookmarkIndex;

  /// The layered style stack the highlights resolve through.
  final StyleEngine _styleEngine = StyleEngine();

  /// Internal controller for the two-page layout; its index counts pairs.
  late PageController _twoPageController;

  /// Guards against recursive synchronization between the controllers.
  bool _isSyncing = false;

  /// The last active layout mode, to detect transitions.
  bool? _lastLayoutMode;

  /// The 0-based page the user actually landed on; the stable reference when
  /// switching layouts.
  late int _currentPage;

  /// Auto-sync is ignored briefly after a layout switch.
  DateTime _switchUntil = DateTime.fromMillisecondsSinceEpoch(0);

  bool get _isSwitching => DateTime.now().isBefore(_switchUntil);

  /// `true` while the user is actively scrolling; drives page deferral.
  final ValueNotifier<bool> _isScrolling = ValueNotifier<bool>(false);

  /// Confirms the scroll has settled before building deferred pages.
  Timer? _settleTimer;

  @override
  void initState() {
    super.initState();
    _currentPage = widget.pageController.initialPage;
    _twoPageController = PageController(
      initialPage: widget.pageController.initialPage ~/ 2,
    );

    widget.pageController.addListener(_syncExternalToInternal);
    _twoPageController.addListener(_syncInternalToExternal);

    _wordHighlightIndex = _wordHighlightIndexer.refresh(widget.wordHighlights);
    _bookmarkIndex = _bookmarkIndexer.refresh(widget.highlights);
    _refreshStyleRules();
  }

  @override
  void didUpdateWidget(covariant QuranPageView oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Deferral turned off at runtime: cancel the pending settle and build.
    if (oldWidget.deferNewPages && !widget.deferNewPages) {
      _settleTimer?.cancel();
      _settleTimer = null;
      if (_isScrolling.value) _isScrolling.value = false;
    }

    if (!identical(oldWidget.wordHighlights, widget.wordHighlights)) {
      _wordHighlightIndex = _wordHighlightIndexer.refresh(
        widget.wordHighlights,
      );
      _refreshStyleRules();
    }
    if (!identical(oldWidget.highlights, widget.highlights)) {
      _bookmarkIndex = _bookmarkIndexer.refresh(widget.highlights);
      _refreshStyleRules();
    }
  }

  /// Rebuilds the highlight-layer rules from the widget's highlight lists.
  void _refreshStyleRules() {
    _styleEngine.clearLayer(StyleLayer.highlight);
    for (final verse in widget.highlights) {
      _styleEngine.addRule(
        StyleRule(
          target: StyleTarget.ayah(verse.surah, verse.verseNumber),
          layer: StyleLayer.highlight,
          backgroundColor: verse.color,
        ),
      );
    }
    for (final word in widget.wordHighlights) {
      _styleEngine.addRule(
        StyleRule(
          target: StyleTarget.word(
            word.surah,
            word.verseNumber,
            word.wordIndex,
          ),
          layer: StyleLayer.highlight,
          textColor: word.textColor,
          backgroundColor: word.backgroundColor,
        ),
      );
    }
  }

  @override
  void dispose() {
    widget.pageController.removeListener(_syncExternalToInternal);
    _twoPageController.removeListener(_syncInternalToExternal);
    _twoPageController.dispose();
    _settleTimer?.cancel();
    _isScrolling.dispose();
    super.dispose();
  }

  // ── Controller synchronization ───────────────────────────────────────────

  /// External (single-page) controller → two-page controller.
  void _syncExternalToInternal() {
    if (_isSyncing || _isSwitching) return;
    if (!widget.pageController.hasClients || !_twoPageController.hasClients) {
      return;
    }
    final externalPage = widget.pageController.page;
    if (externalPage == null) return;
    // Never fight the user's own drag on the two-page view.
    if (_twoPageController.position.isScrollingNotifier.value) return;

    final pageIndex = externalPage.round();
    _currentPage = pageIndex;
    final targetPair = pageIndex ~/ 2;
    if (_twoPageController.page?.round() == targetPair) return;

    _isSyncing = true;
    try {
      _twoPageController.jumpToPage(targetPair);
    } finally {
      _isSyncing = false;
    }
  }

  /// Two-page controller → external controller.
  void _syncInternalToExternal() {
    if (_isSyncing || _isSwitching) return;
    if (!widget.pageController.hasClients || !_twoPageController.hasClients) {
      return;
    }
    // Only follow real user drags, not layout corrections.
    if (!_twoPageController.position.isScrollingNotifier.value) return;

    final internalPage = _twoPageController.page;
    if (internalPage == null) return;
    final pairIndex = internalPage.round();
    final targetSingle = pairIndex * 2;

    // If the external controller is already inside this pair (e.g. after
    // jumping to a surah), leave it where it is.
    final currentExternal = widget.pageController.page?.round();
    if (currentExternal != null && currentExternal ~/ 2 == pairIndex) {
      _currentPage = currentExternal;
      return;
    }

    _isSyncing = true;
    try {
      _currentPage = targetSingle;
      widget.pageController.jumpToPage(targetSingle);
    } finally {
      _isSyncing = false;
    }
  }

  /// Restores both controllers to the last page the user landed on after a
  /// layout switch.
  void _applyCurrentPage() {
    if (!widget.pageController.hasClients || !_twoPageController.hasClients) {
      return;
    }
    final total = widget.quranPagesCount;
    final page = _currentPage.clamp(0, total - 1);
    final pair = page ~/ 2;

    _isSyncing = true;
    try {
      if (widget.pageController.page?.round() != page) {
        widget.pageController.jumpToPage(page);
      }
      if (_twoPageController.page?.round() != pair) {
        _twoPageController.jumpToPage(pair);
      }
    } finally {
      _isSyncing = false;
    }
  }

  // ── Scroll tracking for deferred pages ───────────────────────────────────

  /// Tracks scroll notifications of the active layout only. The widget tree
  /// keeps a stable shape so the PageViews are never recreated.
  Widget _trackScrolling({required bool isActive, required Widget child}) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (!isActive || !widget.deferNewPages) return false;
        if (notification.depth == 0) {
          if (notification is ScrollStartNotification) {
            _settleTimer?.cancel();
            if (!_isScrolling.value) _isScrolling.value = true;
          } else if (notification is ScrollEndNotification) {
            _settleTimer?.cancel();
            _settleTimer = Timer(widget.deferDelay, () {
              if (mounted && _isScrolling.value) _isScrolling.value = false;
            });
          }
        }
        return false;
      },
      child: child,
    );
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (!QuranRepository.instance.isReady) {
      return const SizedBox.shrink();
    }

    final physics = Theme.of(context).platform == TargetPlatform.iOS
        ? const BouncingScrollPhysics()
        : const ClampingScrollPhysics();

    return LetterHighlightTheme(
      highlights: widget.letterHighlights,
      onLetterTap: widget.onLetterTap,
      child: AyahMarkerTheme(
        color: widget.ayahMarkerColor,
        darkColor: widget.ayahMarkerDarkColor,
        builder: widget.ayahMarkerBuilder,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final useTwoPageMode =
                  widget.enableTwoPageLayout && constraints.maxWidth >= 750;

              if (_lastLayoutMode != useTwoPageMode) {
                _lastLayoutMode = useTwoPageMode;
                _switchUntil = DateTime.now().add(
                  const Duration(milliseconds: 250),
                );
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  _applyCurrentPage();
                });
              }

              return Container(
                color: widget.pageBackgroundColor ?? Colors.transparent,
                // Both layouts stay alive so switching modes preserves state.
                child: IndexedStack(
                  index: useTwoPageMode ? 0 : 1,
                  children: [
                    _buildTwoPageLayout(
                      physics: physics,
                      isActive: useTwoPageMode,
                    ),
                    _buildSinglePageLayout(
                      physics: physics,
                      isActive: !useTwoPageMode,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPage(int index, {required bool forceFitConstraints}) {
    final pageNumber = index + 1;
    return AsyncQuranPageSlot(
      key: ValueKey('page_slot_$pageNumber'),
      pageNumber: pageNumber,
      builder: (context, data) => QuranSinglePageWidget(
        key: ValueKey('page_content_$pageNumber'),
        isTajweed: widget.isTajweed,
        page: data.page,
        pageIndex: pageNumber,
        wordHighlightIndex: _wordHighlightIndex,
        bookmarkIndex: _bookmarkIndex,
        styleEngine: _styleEngine,
        onWordTap: widget.onWordTap,
        onVerseTap: widget.onVerseTap,
        onLongPress: widget.onLongPress,
        surahHeaderBuilder: widget.surahHeaderBuilder,
        basmallahBuilder: widget.basmallahBuilder,
        pageHeaderBuilder: widget.pageHeaderBuilder,
        ayahStyle: widget.ayahStyle,
        isDark: widget.isDarkMode,
        pageController: widget.pageController,
        lineOffsets: data.wordOffsets,
        parsedLines: data.parsedLines,
        forceFitConstraints: forceFitConstraints,
        deferWhile: widget.deferNewPages ? _isScrolling : null,
      ),
    );
  }

  Widget _buildSinglePageLayout({
    required ScrollPhysics physics,
    required bool isActive,
  }) {
    return _trackScrolling(
      isActive: isActive,
      child: PageView.builder(
        key: const ValueKey('quran_single_page_layout'),
        controller: widget.pageController,
        physics: physics,
        itemCount: widget.quranPagesCount,
        onPageChanged: isActive
            ? (index) {
                _currentPage = index;
                widget.onPageChanged?.call(index + 1);
              }
            : null,
        itemBuilder: (context, index) {
          if (!isActive) return const SizedBox.expand();
          return Column(
            children: [
              if (widget.topBar != null) widget.topBar!,
              Expanded(
                child: _buildPage(
                  index,
                  forceFitConstraints: widget.forceFitSinglePage,
                ),
              ),
              if (widget.bottomBar != null) widget.bottomBar!,
            ],
          );
        },
      ),
    );
  }

  Widget _buildTwoPageLayout({
    required ScrollPhysics physics,
    required bool isActive,
  }) {
    final pairCount = (widget.quranPagesCount / 2).ceil();

    return _trackScrolling(
      isActive: isActive,
      child: PageView.builder(
        key: const ValueKey('quran_two_page_layout'),
        controller: _twoPageController,
        physics: physics,
        itemCount: pairCount,
        onPageChanged: isActive
            ? (index) {
                final external = widget.pageController.hasClients
                    ? widget.pageController.page?.round()
                    : null;
                final reported = (external != null && external ~/ 2 == index)
                    ? external
                    : index * 2;
                _currentPage = reported;
                widget.onPageChanged?.call(reported + 1);
              }
            : null,
        itemBuilder: (context, index) {
          if (!isActive) return const SizedBox.expand();

          // In an RTL Row the first child lands on the left. The odd page
          // (2i+1) goes left, the even page (2i+2) goes right.
          final leftIndex = index * 2;
          final rightIndex = leftIndex + 1;

          return Column(
            children: [
              if (widget.topBar != null) widget.topBar!,
              Expanded(
                child: Row(
                  textDirection: TextDirection.rtl,
                  children: [
                    Expanded(
                      child: leftIndex < widget.quranPagesCount
                          ? _buildPage(leftIndex, forceFitConstraints: true)
                          : const SizedBox.shrink(),
                    ),
                    Container(
                      width: 2,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.black.withValues(alpha: 0.05),
                            Colors.black.withValues(alpha: 0.15),
                            Colors.black.withValues(alpha: 0.05),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: rightIndex < widget.quranPagesCount
                          ? _buildPage(rightIndex, forceFitConstraints: true)
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
              if (widget.bottomBar != null) widget.bottomBar!,
            ],
          );
        },
      ),
    );
  }
}

/// Loads one page's tables on demand and builds [builder] once they are
/// ready. Until then the slot renders empty; the repository warms the
/// neighbouring pages, so a swipe almost always lands on a warm page.
class AsyncQuranPageSlot extends StatefulWidget {
  /// The 1-based page number to load.
  final int pageNumber;

  /// Builds the page content from its loaded tables.
  final Widget Function(BuildContext context, QuranPageData data) builder;

  /// Creates an [AsyncQuranPageSlot].
  const AsyncQuranPageSlot({
    super.key,
    required this.pageNumber,
    required this.builder,
  });

  @override
  State<AsyncQuranPageSlot> createState() => _AsyncQuranPageSlotState();
}

class _AsyncQuranPageSlotState extends State<AsyncQuranPageSlot> {
  QuranPageData? _data;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant AsyncQuranPageSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageNumber != widget.pageNumber) {
      _data = null;
      _resolve();
    }
  }

  void _resolve() {
    PageInkStore.instance.warmAround(widget.pageNumber);
    final repository = QuranRepository.instance;
    final cached = repository.peekPage(widget.pageNumber);
    if (cached != null) {
      _data = cached;
      return;
    }
    repository.pageAt(widget.pageNumber).then(
      (data) {
        if (mounted && _data == null) {
          setState(() => _data = data);
        }
      },
      onError: (_) {
        // A failed load leaves the slot empty; the next build retries.
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) return const SizedBox.expand();
    return widget.builder(context, data);
  }
}

// ─────────────────────────────────────────────────────────────────────────
// QuranSinglePageWidget
// ─────────────────────────────────────────────────────────────────────────

/// Renders one full mushaf page: its lines plus surah headers, basmallahs
/// and the optional page header. Pages 1 and 2 get a special centered
/// layout; all other pages use the standard 15-line layout.
class QuranSinglePageWidget extends StatefulWidget {
  /// The parsed page model.
  final QuranPage page;

  /// The 1-based page number.
  final int pageIndex;

  /// Fast lookup for word-level highlights.
  final WordHighlightIndex wordHighlightIndex;

  /// Fast lookup for verse-level highlights.
  final BookmarkIndex bookmarkIndex;

  /// The layered style stack the highlights resolve through. When `null`,
  /// the two highlight indexes above are used directly.
  final StyleEngine? styleEngine;

  /// Called when a verse is long-pressed.
  final void Function(int surah, int verse, LongPressStartDetails details)?
      onLongPress;

  /// Called when a word is tapped.
  final void Function(int surah, int verse, int wordIndex, String word)?
      onWordTap;

  /// Called when a verse is tapped.
  final void Function(int surah, int verse)? onVerseTap;

  /// Custom surah header builder.
  final Widget Function(BuildContext context, int surahNumber)?
      surahHeaderBuilder;

  /// Custom basmallah builder.
  final Widget Function(BuildContext context, int surahNumber)?
      basmallahBuilder;

  /// Custom page header builder.
  final Widget Function(BuildContext context, int pageNumber)?
      pageHeaderBuilder;

  /// Optional override for the ayah text style.
  final TextStyle? ayahStyle;

  /// Whether tajweed coloring is enabled.
  final bool isTajweed;

  /// Whether dark mode is active.
  final bool isDark;

  /// Precomputed word offsets per line of this page.
  final Map<int, Map<String, int>> lineOffsets;

  /// The parsed render lines of this page, by line index.
  final Map<int, List<ParsedAyahData>>? parsedLines;

  /// The page controller of the surrounding view (kept for API
  /// compatibility with `qcf_quran_plus`).
  final PageController pageController;

  /// Forces the fit-to-constraints layout (used by the two-page layout).
  final bool forceFitConstraints;

  /// When this listenable is `true` at construction time, the page renders
  /// empty until it flips back to `false`. `null` disables deferral.
  final ValueListenable<bool>? deferWhile;

  /// Creates a [QuranSinglePageWidget].
  const QuranSinglePageWidget({
    super.key,
    required this.page,
    required this.pageIndex,
    required this.wordHighlightIndex,
    required this.bookmarkIndex,
    this.styleEngine,
    this.onLongPress,
    this.onWordTap,
    this.onVerseTap,
    this.surahHeaderBuilder,
    this.basmallahBuilder,
    this.pageHeaderBuilder,
    this.ayahStyle,
    required this.isDark,
    this.isTajweed = true,
    required this.pageController,
    required this.lineOffsets,
    this.parsedLines,
    required this.forceFitConstraints,
    this.deferWhile,
  });

  @override
  State<QuranSinglePageWidget> createState() => _QuranSinglePageWidgetState();
}

class _QuranSinglePageWidgetState extends State<QuranSinglePageWidget> {
  TextStyle? _cachedBaseStyle;
  final Map<double, TextStyle> _styleCache = {};
  Set<int>? _cachedHeaderLines;
  int? _cachedHeaderPageIndex;

  bool _ready = true;
  ValueListenable<bool>? _deferSub;

  @override
  void initState() {
    super.initState();
    final defer = widget.deferWhile;
    // A page whose ink is already decoded is cheap to paint, so it shows at
    // once instead of flashing blank until the swipe settles.
    if (defer != null &&
        defer.value &&
        PageInkStore.instance.peek(widget.pageIndex) == null) {
      _ready = false;
      _deferSub = defer;
      defer.addListener(_onDeferChanged);
    }
  }

  void _onDeferChanged() {
    final defer = _deferSub;
    if (defer == null || defer.value) return;

    defer.removeListener(_onDeferChanged);
    _deferSub = null;
    if (!mounted || _ready) return;

    void markReady() {
      if (mounted) setState(() => _ready = true);
    }

    // The notification may land during layout; defer the setState then.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => markReady());
    } else {
      markReady();
    }
  }

  @override
  void didUpdateWidget(covariant QuranSinglePageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Deferral disabled while still empty: build now.
    if (widget.deferWhile == null && !_ready) {
      _deferSub?.removeListener(_onDeferChanged);
      _deferSub = null;
      _ready = true;
    }

    if (oldWidget.pageIndex != widget.pageIndex ||
        oldWidget.ayahStyle != widget.ayahStyle ||
        oldWidget.isTajweed != widget.isTajweed ||
        oldWidget.isDark != widget.isDark) {
      _cachedBaseStyle = null;
      _styleCache.clear();
      _cachedHeaderLines = null;
      _cachedHeaderPageIndex = null;
    }
  }

  @override
  void dispose() {
    _deferSub?.removeListener(_onDeferChanged);
    super.dispose();
  }

  TextStyle _baseStyle() {
    if (_cachedBaseStyle != null) return _cachedBaseStyle!;
    final defaultStyle = QuranTextStyles.qcfStyle(
      height: 1.45,
      pageNumber: widget.pageIndex,
      isTajweed: widget.isTajweed,
      isDark: widget.isDark,
    );
    return _cachedBaseStyle = widget.ayahStyle == null
        ? defaultStyle
        : defaultStyle.merge(widget.ayahStyle);
  }

  TextStyle _styleFor(double fontSize) {
    final cached = _styleCache[fontSize];
    if (cached != null) return cached;
    final style = _baseStyle().copyWith(fontSize: fontSize);
    _styleCache[fontSize] = style;
    return style;
  }

  Set<int> _headerLines() {
    if (_cachedHeaderPageIndex == widget.pageIndex &&
        _cachedHeaderLines != null) {
      return _cachedHeaderLines!;
    }

    final indices = <int>{};
    final seen = <int>{};
    for (var l = 0; l < widget.page.lines.length; l++) {
      final line = widget.page.lines[l];
      if (line.ayahs.isNotEmpty &&
          line.ayahs.first.ayahNumber == 1 &&
          seen.add(line.ayahs.first.surahNumber)) {
        indices.add(l);
      }
    }

    _cachedHeaderLines = indices;
    _cachedHeaderPageIndex = widget.pageIndex;
    return indices;
  }

  @override
  Widget build(BuildContext context) {
    // Deferred while scrolling: stay empty until the scroll settles.
    if (!_ready) return const SizedBox.expand();

    final orientation = MediaQuery.orientationOf(context);

    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableSize = Size(
            constraints.maxWidth,
            constraints.maxHeight,
          );
          if (widget.pageIndex == 1 || widget.pageIndex == 2) {
            return _buildFirstTwoPages(availableSize, orientation);
          }
          return _buildStandardPage(availableSize, orientation);
        },
      ),
    );
  }

  /// The centered layout of the first two mushaf pages.
  Widget _buildFirstTwoPages(Size availableSize, Orientation orientation) {
    final shouldFit =
        orientation == Orientation.portrait || widget.forceFitConstraints;

    final children = <Widget>[];

    if (widget.pageHeaderBuilder != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8.0),
          child: widget.pageHeaderBuilder!(context, widget.pageIndex),
        ),
      );
    }

    var flexCount = 0;
    final flexChildren = <Widget>[];

    if (widget.page.ayahs.isNotEmpty) {
      final surahNumber = widget.page.ayahs.first.surahNumber;
      final header = widget.surahHeaderBuilder?.call(context, surahNumber) ??
          SurahHeaderWidget(suraNumber: surahNumber, isDark: widget.isDark);
      final basmallah = widget.pageIndex == 2
          ? (widget.basmallahBuilder?.call(context, surahNumber) ??
              BasmallahWidget(surahNumber, isDark: widget.isDark))
          : null;
      final group = _SurahStart(header: header, basmallah: basmallah);
      flexChildren.add(
        shouldFit
            ? Expanded(
                flex: basmallah == null ? 1 : 2,
                child: Center(child: group),
              )
            : group,
      );
      flexCount += basmallah == null ? 1 : 2;
    }

    for (var i = 0; i < widget.page.lines.length; i++) {
      final line = widget.page.lines[i];
      final isCentered = line.ayahs.isNotEmpty && line.ayahs.last.centered;
      final fit = isCentered
          ? BoxFit.scaleDown
          : (shouldFit ? BoxFit.contain : BoxFit.fitWidth);

      final lineWidget = _buildLine(
        line,
        availableSize,
        fit,
        i,
        isCentered: isCentered,
      );

      flexChildren.add(
        shouldFit
            ? Expanded(child: Center(child: lineWidget))
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: lineWidget,
              ),
      );
      flexCount++;
    }

    if (shouldFit) {
      // Balance the remaining vertical space above and below the content.
      final emptyFlex = (15 - flexCount).clamp(0, 15);
      if (emptyFlex > 0) {
        final topEmpty = emptyFlex ~/ 2;
        final bottomEmpty = emptyFlex - topEmpty;
        if (topEmpty > 0) children.add(Spacer(flex: topEmpty));
        children.addAll(flexChildren);
        if (bottomEmpty > 0) children.add(Spacer(flex: bottomEmpty));
      } else {
        children.addAll(flexChildren);
      }
    } else {
      children.addAll(flexChildren);
    }

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );

    return shouldFit
        ? content
        : Center(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: content,
            ),
          );
  }

  /// The standard layout of pages 3-604.
  Widget _buildStandardPage(Size availableSize, Orientation orientation) {
    final shouldFit =
        orientation == Orientation.portrait || widget.forceFitConstraints;
    final headerLines = _headerLines();

    final children = <Widget>[];

    if (widget.pageHeaderBuilder != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8.0),
          child: widget.pageHeaderBuilder!(context, widget.pageIndex),
        ),
      );
    }

    var flexCount = 0;

    for (var lineIndex = 0; lineIndex < widget.page.lines.length; lineIndex++) {
      final line = widget.page.lines[lineIndex];

      // Insert the surah header and basmallah where a new surah starts.
      if (headerLines.contains(lineIndex) && line.ayahs.isNotEmpty) {
        final surahNumber = line.ayahs.first.surahNumber;
        final header = widget.surahHeaderBuilder?.call(context, surahNumber) ??
            SurahHeaderWidget(suraNumber: surahNumber, isDark: widget.isDark);
        // Surah At-Tawbah (9) has no basmallah.
        final basmallah = surahNumber == 9
            ? null
            : (widget.basmallahBuilder?.call(context, surahNumber) ??
                BasmallahWidget(surahNumber, isDark: widget.isDark));
        final group = _SurahStart(header: header, basmallah: basmallah);
        children.add(
          shouldFit
              ? Expanded(
                  flex: basmallah == null ? 1 : 2,
                  child: Center(child: group),
                )
              : group,
        );
        flexCount += basmallah == null ? 1 : 2;
      }

      final isCentered = line.ayahs.isNotEmpty && line.ayahs.last.centered;
      final fit = isCentered
          ? BoxFit.scaleDown
          : (shouldFit ? BoxFit.contain : BoxFit.fitWidth);

      Widget lineWidget = _buildLine(
        line,
        availableSize,
        fit,
        lineIndex,
        isCentered: isCentered,
      );

      // Centered lines take 98% of the width for visual balance.
      lineWidget = isCentered
          ? Center(
              child: FractionallySizedBox(widthFactor: 0.98, child: lineWidget),
            )
          : Center(
              child: SizedBox(width: double.infinity, child: lineWidget),
            );

      children.add(
        shouldFit
            ? Expanded(child: lineWidget)
            : Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: lineWidget,
              ),
      );
      flexCount++;
    }

    // Fill leftover space so the page stays vertically centered.
    if (shouldFit && flexCount > 0 && flexCount < 15) {
      children.add(Spacer(flex: 15 - flexCount));
    }

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 4.0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );

    return shouldFit
        ? content
        : Center(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: content,
            ),
          );
  }

  List<ParsedAyahData> _parsedFallback(Line line, int lineIndex) {
    final repo = QuranRepository.instance;
    return parseQuranLine(line, widget.lineOffsets[lineIndex], (s, a) {
      final qcf = repo.verseAt(s, a).qcfData.trimRight();
      return qcf.isEmpty ? '' : qcf.substring(qcf.length - 1);
    });
  }

  Widget _buildLine(
    Line line,
    Size availableSize,
    BoxFit boxFit,
    int lineIndex, {
    bool isCentered = false,
  }) {
    final parsedAyahs =
        widget.parsedLines?[lineIndex] ?? _parsedFallback(line, lineIndex);

    var fontSize = 45.0;
    if (isCentered && availableSize.width < 600) {
      fontSize = availableSize.width * 0.055;
    }

    return QuranLine(
      parsedAyahs: parsedAyahs,
      pageNumber: widget.pageIndex,
      wordHighlightIndex: widget.wordHighlightIndex,
      bookmarkIndex: widget.bookmarkIndex,
      styleEngine: widget.styleEngine,
      onWordTap: widget.onWordTap,
      onVerseTap: widget.onVerseTap,
      boxFit: boxFit,
      onLongPress: widget.onLongPress,
      ayahStyle: _styleFor(fontSize),
      isTajweed: widget.isTajweed,
      isDark: widget.isDark,
    );
  }
}

/// A surah banner with its basmalah, as one group: the basmalah sits a fixed
/// fraction of the banner height below it on every screen, and the group
/// scales down together when its slot is short (landscape, small screens).
class _SurahStart extends StatelessWidget {
  const _SurahStart({required this.header, this.basmallah});

  final Widget header;
  final Widget? basmallah;

  @override
  Widget build(BuildContext context) {
    final basmallah = this.basmallah;
    return LayoutBuilder(
      builder: (context, c) {
        final w =
            c.maxWidth.isFinite ? c.maxWidth : MediaQuery.sizeOf(context).width;
        final bannerH = (w * 0.96).clamp(0.0, 900.0) * 403 / 3421;
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: w,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                header,
                if (basmallah != null) ...[
                  SizedBox(height: bannerH * 0.2),
                  basmallah,
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
