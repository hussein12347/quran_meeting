import 'dart:async';

import 'ayah_marker.dart';
import 'letter_highlight.dart';
import 'package:flutter/material.dart';

import '../engine/ink_layout.dart';
import '../engine/qvp_paint.dart';
import '../engine/style_layers.dart';
import '../services/highlight_index.dart';
import '../services/page_ink_store.dart';
import '../services/parsed_quran_data.dart';
import '../services/quran_repository.dart';
import '../engine/tajweed_ink.dart';
import 'highlight_bands.dart';
import 'ink_view.dart';

/// Renders one line of a mushaf page from the engine's vector page.
///
/// The line is looked up in the decoded page file (`NNN.qvp`) through the
/// words of [parsedAyahs]: the printed line that holds them is drawn at its
/// true position, so every line has the exact shape of the printed mushaf.
/// Supports word-level highlights, verse-level (bookmark) highlights, word
/// and verse taps, and verse long-presses. The line scales to the available
/// width like the engine's own renderers.
class QuranLine extends StatefulWidget {
  /// The parsed ayahs that make up this line.
  final List<ParsedAyahData> parsedAyahs;

  /// The 1-based page number; selects the page file.
  final int pageNumber;

  /// Fast lookup for word-level highlights.
  final WordHighlightIndex wordHighlightIndex;

  /// Fast lookup for verse-level highlights.
  final BookmarkIndex bookmarkIndex;

  /// The layered style stack the highlights resolve through. When `null`,
  /// the two highlight indexes above are used directly.
  final StyleEngine? styleEngine;

  /// How the line fits its parent.
  final BoxFit boxFit;

  /// Called when a verse is long-pressed: `(surah, verse, details)`.
  final void Function(
    int surahNumber,
    int verseNumber,
    LongPressStartDetails details,
  )? onLongPress;

  /// Called when a word is tapped: `(surah, verse, wordIndex, word)`.
  final void Function(
    int surahNumber,
    int verseNumber,
    int wordIndex,
    String word,
  )? onWordTap;

  /// Called when a verse is tapped: `(surah, verse)`.
  final void Function(int surahNumber, int verseNumber)? onVerseTap;

  /// Optional style override. Its colour (when set) is the ink colour.
  final TextStyle? ayahStyle;

  /// Whether mark-family colouring (pause and sajdah signs) is enabled.
  final bool isTajweed;

  /// Whether dark mode is active.
  final bool isDark;

  /// Creates a [QuranLine].
  const QuranLine({
    super.key,
    required this.parsedAyahs,
    required this.pageNumber,
    this.wordHighlightIndex = WordHighlightIndex.empty,
    this.bookmarkIndex = BookmarkIndex.empty,
    this.styleEngine,
    this.boxFit = BoxFit.fill,
    this.onLongPress,
    this.onWordTap,
    this.onVerseTap,
    this.ayahStyle,
    this.isTajweed = true,
    this.isDark = false,
  });

  @override
  State<QuranLine> createState() => _QuranLineState();
}

class _QuranLineState extends State<QuranLine> {
  InkPage? _ink;
  Object? _error;
  InkLayout? _layout;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant QuranLine old) {
    super.didUpdateWidget(old);
    if (old.pageNumber != widget.pageNumber ||
        old.parsedAyahs != widget.parsedAyahs) {
      _layout = null;
      _resolve();
    }
  }

  void _resolve() {
    final store = PageInkStore.instance;
    final peeked = store.peek(widget.pageNumber);
    if (peeked != null) {
      _ink = peeked;
      _error = null;
      return;
    }
    _ink = null;
    _error = null;
    final wanted = widget.pageNumber;
    store.load(wanted).then(
      (ink) {
        if (!mounted || widget.pageNumber != wanted) return;
        setState(() {
          _ink = ink;
          _layout = null;
        });
      },
      onError: (Object e) {
        if (!mounted || widget.pageNumber != wanted) return;
        setState(() => _error = e);
      },
    );
  }

  /// The index of the printed line the parsed ayahs sit on, or -1.
  int _lineIndex(InkPage ink) {
    final page = ink.page;
    for (final ayah in widget.parsedAyahs) {
      for (final word in ayah.words) {
        final w = word.wordIndex;
        if (w == null) continue;
        final index = page.indexOfWord(
          ayah.surahNumber,
          ayah.ayahNumber,
          w + 1,
        );
        if (index >= 0) return page.words[index].line;
      }
    }
    // A line that holds only an ayah's tail: find its marker.
    for (final ayah in widget.parsedAyahs) {
      for (var i = page.words.length - 1; i >= 0; i--) {
        final w = page.words[i];
        if (w.surah == ayah.surahNumber && w.ayah == ayah.ayahNumber) {
          return w.line;
        }
      }
    }
    return -1;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.parsedAyahs.isEmpty) return const SizedBox.shrink();
    final ink = _ink;
    if (_error != null) {
      return GestureDetector(
        onTap: () => setState(_resolve),
        child: const Center(
          child: Icon(Icons.cloud_off, size: 18, color: Colors.grey),
        ),
      );
    }
    final ratio = InkMetrics.blockWidth / InkMetrics.standardPitch;
    if (ink == null) {
      return AspectRatio(aspectRatio: ratio, child: const SizedBox.expand());
    }
    final lineIndex = _lineIndex(ink);
    if (lineIndex < 0) return const SizedBox.shrink();
    final layout = _layout ??= layoutPrintedLine(ink, lineIndex);

    return LayoutBuilder(
      builder: (context, constraints) {
        var w = constraints.maxWidth.isFinite ? constraints.maxWidth : 360.0;
        var h = w / layout.width * layout.height;
        final contain = widget.boxFit == BoxFit.contain ||
            widget.boxFit == BoxFit.scaleDown ||
            widget.boxFit == BoxFit.none;
        if (contain &&
            constraints.maxHeight.isFinite &&
            h > constraints.maxHeight) {
          h = constraints.maxHeight;
          w = h / layout.height * layout.width;
        }
        final scale = w / layout.width;
        return Center(
          child: SizedBox(
            width: layout.width * scale,
            height: layout.height * scale,
            child: _buildInk(context, layout, scale),
          ),
        );
      },
    );
  }

  Widget _buildInk(BuildContext context, InkLayout layout, double scale) {
    final engine = widget.styleEngine;
    final ambient = DefaultTextStyle.of(context).style.color;
    final inkColor = widget.ayahStyle?.color ??
        ambient ??
        (widget.isDark ? Colors.white : Colors.black);
    final markerTheme = AyahMarkerTheme.maybeOf(context);
    final letterTheme = LetterHighlightTheme.maybeOf(context);
    final palette = InkPalette.resolve(
      markerColor: markerTheme?.color,
      markerDarkColor: markerTheme?.darkColor,
      ink: inkColor,
      isDark: widget.isDark,
      family: widget.isTajweed,
    );

    final wordColors = <Color?>[];
    for (final placed in layout.words) {
      final s = placed.word.surah;
      final a = placed.word.ayah;
      final idx = placed.word.word - 1;
      final Color? text = engine != null
          ? engine.resolve(surah: s, ayah: a, wordIndex: idx).textColor
          : widget.wordHighlightIndex.lookup(s, a, idx)?.textColor;
      wordColors.add(text);
    }
    final bands = buildHighlightBands(
      layout,
      isDark: widget.isDark,
      ayahColor: (s, a) => engine != null
          ? engine.resolve(surah: s, ayah: a).backgroundColor
          : widget.bookmarkIndex.lookup(s, a)?.color,
      wordColor: (s, a, w) => engine != null
          ? engine.resolve(surah: s, ayah: a, wordIndex: w).backgroundColor
          : widget.wordHighlightIndex.lookup(s, a, w)?.backgroundColor,
    );

    final logical = <String, String>{};
    for (final ayah in widget.parsedAyahs) {
      for (final w in ayah.words) {
        if (w.wordIndex != null && w.logicalWord != null) {
          logical['${ayah.surahNumber}:${ayah.ayahNumber}:${w.wordIndex}'] =
              w.logicalWord!;
        }
      }
    }

    TajweedInk.prewarmEnabled = palette.tajweed;
    if (palette.tajweed) {
      unawaited(QuranRepository.instance.ensureTajweedLoaded());
    }
    final hasTap = widget.onWordTap != null || widget.onVerseTap != null;
    return InkLayoutView(
      markerBuilder: markerTheme?.builder,
      letterHighlights: letterTheme?.highlights ?? const [],
      onLetterTap: letterTheme?.onLetterTap,
      layout: layout,
      scale: scale,
      palette: palette,
      wordColors: wordColors,
      bands: bands,
      onTap: hasTap
          ? (hit) {
              final word = hit.word;
              if (word != null && widget.onWordTap != null) {
                final text = logical['${hit.surah}:${hit.ayah}:${word - 1}'];
                if (text != null) {
                  widget.onWordTap!(hit.surah, hit.ayah, word - 1, text);
                }
              }
              widget.onVerseTap?.call(hit.surah, hit.ayah);
            }
          : null,
      onLongPress: widget.onLongPress == null
          ? null
          : (hit, details) => widget.onLongPress!(hit.surah, hit.ayah, details),
    );
  }
}
