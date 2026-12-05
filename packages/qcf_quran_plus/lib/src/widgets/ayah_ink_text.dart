import 'package:flutter/material.dart';

import 'ayah_marker.dart';
import 'letter_highlight.dart';
import '../engine/ink_layout.dart';
import '../models/highlight_word.dart';
import '../services/page_ink_store.dart';
import 'highlight_bands.dart';
import 'ink_view.dart';

/// One ayah drawn from the engine's vector ink and reflowed to the width it
/// is given (the engine's *passage* layout). Used by the surah reader.
class AyahInkText extends StatefulWidget {
  /// The surah number.
  final int surah;

  /// The ayah number.
  final int ayah;

  /// The mushaf page the ayah starts on.
  final int page;

  /// How many logical words the ayah has (to know whether it continues on
  /// the next page).
  final int wordCount;

  /// The logical words, for tap callbacks.
  final List<String> logicalWords;

  /// Text size; one em is 24 page units of ink.
  final double fontSize;

  /// The ink colour.
  final Color color;

  /// Whether dark mode is active.
  final bool isDark;

  /// Whether mark-family colouring is on.
  final bool family;

  /// Word highlights of this ayah, by 0-based word index.
  final Map<int, WordHighlight> highlights;

  /// Called when a word is tapped.
  final void Function(int surah, int verse, int wordIndex, String word)?
      onWordTap;

  /// Creates an [AyahInkText].
  const AyahInkText({
    super.key,
    required this.surah,
    required this.ayah,
    required this.page,
    required this.wordCount,
    required this.logicalWords,
    required this.fontSize,
    required this.color,
    required this.isDark,
    required this.family,
    this.highlights = const {},
    this.onWordTap,
  });

  @override
  State<AyahInkText> createState() => _AyahInkTextState();
}

class _AyahInkTextState extends State<AyahInkText> {
  InkAyahItems? _items;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AyahInkText old) {
    super.didUpdateWidget(old);
    if (old.surah != widget.surah ||
        old.ayah != widget.ayah ||
        old.page != widget.page) {
      _items = null;
      _load();
    }
  }

  Future<void> _load() async {
    final store = PageInkStore.instance;
    final wanted = (widget.surah, widget.ayah);
    try {
      final first = await store.load(widget.page);
      var items = collectAyah(first, widget.surah, widget.ayah);
      if (items.words.length < widget.wordCount - 1 && widget.page < 604) {
        final next = await store.load(widget.page + 1);
        final more = collectAyah(next, widget.surah, widget.ayah);
        items = InkAyahItems(
            widget.surah,
            widget.ayah,
            [
              ...items.words,
              ...more.words,
            ],
            more.marker ?? items.marker,
            sajdahs: [...items.sajdahs, ...more.sajdahs]);
      }
      if (!mounted || wanted != (widget.surah, widget.ayah)) return;
      setState(() {
        _items = items;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (_failed) {
      return GestureDetector(
        onTap: () {
          setState(() => _failed = false);
          _load();
        },
        child: const Icon(Icons.cloud_off, size: 18, color: Colors.grey),
      );
    }
    if (items == null) return SizedBox(height: widget.fontSize * 1.6);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 360.0;
        final scale = widget.fontSize / 24;
        final layout = layoutPassage([items], width / scale);
        final markerTheme = AyahMarkerTheme.maybeOf(context);
        final letterTheme = LetterHighlightTheme.maybeOf(context);
        final palette = InkPalette.resolve(
          markerColor: markerTheme?.color,
          markerDarkColor: markerTheme?.darkColor,
          ink: widget.color,
          isDark: widget.isDark,
          family: widget.family,
        );
        final colors = <Color?>[
          for (final w in layout.words)
            widget.highlights[w.word.word - 1]?.textColor,
        ];
        final bands = buildHighlightBands(
          layout,
          isDark: widget.isDark,
          ayahColor: (s, a) => null,
          wordColor: (s, a, w) => widget.highlights[w]?.backgroundColor,
        );
        return Align(
          alignment: Alignment.centerRight,
          child: InkLayoutView(
            markerBuilder: markerTheme?.builder,
            letterHighlights: letterTheme?.highlights ?? const [],
            onLetterTap: letterTheme?.onLetterTap,
            layout: layout,
            scale: scale,
            palette: palette,
            wordColors: colors,
            bands: bands,
            onTap: widget.onWordTap == null
                ? null
                : (hit) {
                    final w = hit.word;
                    if (w == null) return;
                    final i = w - 1;
                    final text = i < widget.logicalWords.length
                        ? widget.logicalWords[i]
                        : '';
                    widget.onWordTap!(hit.surah, hit.ayah, i, text);
                  },
          ),
        );
      },
    );
  }
}
