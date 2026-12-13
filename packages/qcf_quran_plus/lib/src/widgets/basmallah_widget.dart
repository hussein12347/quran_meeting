import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../engine/qvp_page.dart';
import '../engine/qvp_paint.dart';
import '../services/page_ink_store.dart';
import '../services/quran_repository.dart';
import 'ink_shape.dart';

/// The decorative Basmallah shown between the surah header and its first
/// ayah.
///
/// Draws the engine's basmalah ink: the vector outlines of the Basmallah
/// decoration of the mushaf (taken from the bundled page 2 file), the same
/// ink the printed page carries.
class BasmallahWidget extends StatefulWidget {
  /// The 1-based surah number this Basmallah belongs to.
  final int surahNumber;

  /// Optional font size. It is kept for API compatibility and sets the
  /// size of the drawing (the ink is 4.6 times as wide as the size).
  /// When `null`, a responsive size is derived from the screen width.
  final double? fontSize;

  /// Whether the Mushaf itself is in dark mode (independent of the host app theme).
  final bool isDark;

  /// Optional explicit ink color override for the Basmallah.
  final Color? color;

  /// Creates a [BasmallahWidget].
  const BasmallahWidget(
    this.surahNumber, {
    super.key,
    this.fontSize,
    this.isDark = false,
    this.color,
  });

  @override
  State<BasmallahWidget> createState() => _BasmallahWidgetState();
}

class _BasmallahWidgetState extends State<BasmallahWidget> {
  InkPage? _page;
  int _pageNumber = 2;

  /// The compact basmalah of page 2 is 105.7 units wide. The basmalahs that
  /// open the other surahs are justified with a long kashida (187.6 units) and
  /// carry the marks of that page; they are drawn at the same letter size.
  static const double _compactWidth = 105.7;

  @override
  void initState() {
    super.initState();
    _pageNumber = _startPage(widget.surahNumber);
    _load();
  }

  @override
  void didUpdateWidget(covariant BasmallahWidget old) {
    super.didUpdateWidget(old);
    if (old.surahNumber != widget.surahNumber) {
      _pageNumber = _startPage(widget.surahNumber);
      _load();
    }
  }

  static int _startPage(int surah) {
    try {
      return QuranRepository.instance.atlas.pageOf(surah, 1);
    } catch (_) {
      return 2;
    }
  }

  void _load() {
    final store = PageInkStore.instance;
    _page = store.peek(_pageNumber);
    if (_page == null) {
      final wanted = _pageNumber;
      store.load(wanted).then((ink) {
        if (mounted && _pageNumber == wanted) setState(() => _page = ink);
      }, onError: (Object _) {
        // Fall back to the compact basmalah of page 2.
        if (mounted && _pageNumber == wanted && wanted != 2) {
          _pageNumber = 2;
          _load();
          setState(() {});
        }
      });
    }
  }

  QvpDecoration? _decoration(InkPage ink) {
    QvpDecoration? any;
    for (final d in ink.page.decorations) {
      if (d.kind != QvpDecorationKind.basmalah) continue;
      if (d.surah == widget.surahNumber) return d;
      any ??= d;
    }
    return any;
  }

  QvpBox? _boundsOf(InkPage ink, QvpDecoration d) {
    QvpBox? box;
    for (var p = d.firstPath; p < d.firstPath + d.pathCount; p++) {
      final b = ink.page.pathBounds(p);
      if (b == null) continue;
      box = box == null ? b : box.union(b);
    }
    return box;
  }

  /// A few start pages (An-Nisa, Al-Isra and Saba) carry a stray hamza of
  /// the surah name inside the basmalah outline (the outline is 59 units
  /// high instead of 25). The stray ink sits in the title band above, so the
  /// basmalah is drawn clipped to the band below the title. Returns the
  /// split y, or null for a normal basmalah.
  double? _splitY(InkPage ink, QvpDecoration basmalah, QvpBox basBox) {
    if (basBox.height <= 40) return null;
    QvpBox? title;
    for (final d in ink.page.decorations) {
      if (d.kind != QvpDecorationKind.surahName) continue;
      final b = _boundsOf(ink, d);
      if (b == null) continue;
      if (d.surah == widget.surahNumber) return b.bottom + 2;
      title ??= b;
    }
    if (title != null) return title.bottom + 2;
    return basBox.bottom - 26;
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.color ?? (widget.isDark ? Colors.white : Colors.black);
    final ink = _page;
    final mq = MediaQuery.sizeOf(context).width;
    final deco = ink == null ? null : _decoration(ink);
    if (ink != null && deco == null && _pageNumber != 2) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _pageNumber == 2) return;
        setState(() {
          _pageNumber = 2;
          _load();
        });
      });
    }
    if (ink == null || deco == null) {
      return SizedBox(height: (widget.fontSize ?? mq * 0.0533) * 1.4);
    }
    QvpBox? box;
    for (var p = deco.firstPath; p < deco.firstPath + deco.pathCount; p++) {
      final b = ink.page.pathBounds(p);
      if (b == null) continue;
      box = box == null ? b : box.union(b);
    }
    final stretch = box == null ? 1.0 : box.width / _compactWidth;
    final split = box == null ? null : _splitY(ink, deco, box);
    final clip = split == null
        ? null
        : ui.Rect.fromLTRB(-1e6, split, 1e6, 1e6);
    return LayoutBuilder(
      builder: (context, c) {
        // Without an explicit size the compact basmalah takes about 45% of the
        // width it is given (as in the printed mushaf), the justified ones the
        // same letter size, never more than 85% of the width, and all shrink
        // to fit the height of their slot.
        final avail = c.maxWidth.isFinite ? c.maxWidth : mq;
        final base = widget.fontSize != null
            ? widget.fontSize! * 4.6
            : (avail * 0.45).clamp(80.0, 420.0);
        final width = (base * stretch).clamp(0.0, avail * 0.85);
        final maxH = widget.fontSize == null && c.maxHeight.isFinite
            ? c.maxHeight * 0.75
            : null;
        return RepaintBoundary(
          child: Padding(
            padding: const EdgeInsets.only(top: 2.0),
            child: InkShape(
              ink: ink,
              firstPath: deco.firstPath,
              pathCount: deco.pathCount,
              color: color,
              width: width,
              maxHeight: maxH,
              clipRect: clip,
            ),
          ),
        );
      },
    );
  }
}
