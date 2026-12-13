import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../engine/qvp_page.dart';
import '../engine/qvp_paint.dart';
import '../services/page_ink_store.dart';
import '../services/quran_repository.dart';
import 'ink_shape.dart';

/// The decorative banner that introduces a surah on a mushaf page.
///
/// Draws the bundled banner image with the surah name over it. The name is
/// the engine's own title ink (`surah-names/NNN.qvp` of the quran-engine
/// data release, bundled with the package), drawn as vector outlines.
/// Scales with the available width.
///
/// A few surah titles (An-Nisa, Al-Isra and Saba) miss their hamza in the
/// title file: the page data merged it into the basmalah outline of the
/// surah's start page. The missing piece is recovered from the start page
/// and drawn with the name, so every title is complete.
class SurahHeaderWidget extends StatefulWidget {
  /// The 1-based surah number (1-114).
  final int suraNumber;

  /// Whether the Mushaf itself is in dark mode (independent of the host app theme).
  final bool isDark;

  /// Optional explicit ink color override for the surah name.
  final Color? color;

  /// Creates a [SurahHeaderWidget].
  const SurahHeaderWidget({
    super.key,
    required this.suraNumber,
    this.isDark = false,
    this.color,
  });

  static const String _imagePath = 'assets/surah_banner.png';
  static const AssetImage _asset = AssetImage(
    _imagePath,
    package: 'qcf_quran_plus',
  );

  static ResizeImage _resolveImage(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final width = MediaQuery.sizeOf(context).width * 0.9;
    return ResizeImage(
      _asset,
      width: (width * dpr).round(),
      allowUpscaling: false,
    );
  }

  /// Warms the banner in the image cache; call from a splash screen to avoid
  /// a first-frame flash.
  static Future<void> precache(BuildContext context) {
    return precacheImage(_resolveImage(context), context);
  }

  @override
  State<SurahHeaderWidget> createState() => _SurahHeaderWidgetState();
}

/// Ink a surah title misses, recovered from the start page's basmalah
/// outline (see [SurahHeaderWidget]).
class _StrayInk {
  final InkPage page;
  final int firstPath;
  final int pathCount;

  /// Clip selecting the stray band, in the page's ink coordinates.
  final ui.Rect clip;

  /// Bounds of the clipped stray ink, shifted into title-file coordinates.
  final ui.Rect rect;

  const _StrayInk(this.page, this.firstPath, this.pathCount, this.clip,
      this.rect);
}

class _SurahHeaderWidgetState extends State<SurahHeaderWidget> {
  InkPage? _title;
  _StrayInk? _stray;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant SurahHeaderWidget old) {
    super.didUpdateWidget(old);
    if (old.suraNumber != widget.suraNumber) _load();
  }

  void _load() {
    final store = PageInkStore.instance;
    _title = store.peekSurahName(widget.suraNumber);
    _stray = null;
    if (_title != null) {
      _loadStray();
      return;
    }
    final wanted = widget.suraNumber;
    store.loadSurahName(wanted).then((ink) {
      if (mounted && widget.suraNumber == wanted) {
        setState(() => _title = ink);
        _loadStray();
      }
    }, onError: (Object _) {});
  }

  static QvpBox? _boundsOf(InkPage ink, int firstPath, int pathCount) {
    QvpBox? box;
    for (var p = firstPath; p < firstPath + pathCount; p++) {
      final b = ink.page.pathBounds(p);
      if (b == null) continue;
      box = box == null ? b : box.union(b);
    }
    return box;
  }

  /// Looks for title ink the page data merged into the start page's
  /// basmalah outline and prepares it for drawing with the name.
  Future<void> _loadStray() async {
    final wanted = widget.suraNumber;
    try {
      final pageNo = QuranRepository.instance.atlas.pageOf(wanted, 1);
      final store = PageInkStore.instance;
      final page = store.peek(pageNo) ?? await store.load(pageNo);
      QvpDecoration? bas;
      QvpBox? basBox;
      QvpBox? titleBox;
      for (final d in page.page.decorations) {
        if (d.kind == QvpDecorationKind.basmalah && d.surah == wanted) {
          final b = _boundsOf(page, d.firstPath, d.pathCount);
          if (b != null && b.height > 40) {
            bas = d;
            basBox = b;
          }
        }
        if (d.kind == QvpDecorationKind.surahName && d.surah == wanted) {
          titleBox = _boundsOf(page, d.firstPath, d.pathCount);
        }
      }
      if (bas == null || basBox == null || titleBox == null) return;
      // The stray ink sits in the title band above the basmalah.
      final clip = ui.Rect.fromLTRB(-1e6, -1e6, 1e6, titleBox.bottom + 2);
      ui.Rect? hb;
      for (var p = bas.firstPath; p < bas.firstPath + bas.pathCount; p++) {
        final clipped = ui.Path.combine(
          ui.PathOperation.intersect,
          page.paths.pathAt(p),
          ui.Path()..addRect(clip),
        );
        final r = clipped.getBounds();
        if (!r.isEmpty) hb = hb == null ? r : hb.expandToInclude(r);
      }
      if (hb == null) return;
      final stray = _StrayInk(
        page,
        bas.firstPath,
        bas.pathCount,
        clip,
        ui.Rect.fromLTWH(
          hb.left - titleBox.left,
          hb.top - titleBox.top,
          hb.width,
          hb.height,
        ),
      );
      if (mounted && widget.suraNumber == wanted) {
        setState(() => _stray = stray);
      }
    } catch (_) {}
  }

  /// The surah name over the banner, completed with its stray ink when the
  /// title file misses a piece. The whole name (stray piece included) keeps
  /// the usual limits: at most 29% of the header width and 74% of the
  /// banner height.
  Widget _nameInk(InkPage title, double headerWidth, double bannerHeight,
      Color color) {
    final nameW = headerWidth * 0.29;
    final maxH = bannerHeight * 0.74;
    final stray = _stray;
    if (stray == null) {
      return InkShape(
        ink: title,
        firstPath: 0,
        pathCount: title.page.paths.length,
        color: color,
        width: nameW,
        maxHeight: maxH,
      );
    }
    final nb = _boundsOf(title, 0, title.page.paths.length);
    if (nb == null || nb.width <= 0) return const SizedBox.shrink();
    final nameRect = ui.Rect.fromLTWH(nb.left, nb.top, nb.width, nb.height);
    final u = nameRect.expandToInclude(stray.rect);
    var s = nameW / u.width;
    if (u.height * s > maxH) s = maxH / u.height;
    return SizedBox(
      width: u.width * s,
      height: u.height * s,
      child: Stack(
        children: [
          Positioned(
            left: (nameRect.left - u.left) * s,
            top: (nameRect.top - u.top) * s,
            child: InkShape(
              ink: title,
              firstPath: 0,
              pathCount: title.page.paths.length,
              color: color,
              width: nameRect.width * s,
            ),
          ),
          Positioned(
            left: (stray.rect.left - u.left) * s,
            top: (stray.rect.top - u.top) * s,
            child: InkShape(
              ink: stray.page,
              firstPath: stray.firstPath,
              pathCount: stray.pathCount,
              color: color,
              width: stray.rect.width * s,
              clipRect: stray.clip,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.color ?? (widget.isDark ? Colors.white : Colors.black);
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width;
          // As wide as the text block, like the banner of the printed mushaf
          // (a hair narrower so the frame does not touch the page edge), and
          // capped so it does not grow huge on a wide web page.
          final headerWidth = (availableWidth * 0.96).clamp(0.0, 900.0);
          final bannerHeight = headerWidth * 403 / 3421;
          final title = _title;

          return Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            alignment: Alignment.center,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Image(
                  image: SurahHeaderWidget._resolveImage(context),
                  width: headerWidth,
                  height: bannerHeight,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.low,
                ),
                if (title != null)
                  _nameInk(title, headerWidth, bannerHeight, color),
              ],
            ),
          );
        },
      ),
    );
  }
}
