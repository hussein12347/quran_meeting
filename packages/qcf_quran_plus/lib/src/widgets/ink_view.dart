import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'ayah_marker.dart';

import '../engine/hit_test.dart';
import '../engine/letter_geometry.dart';
import '../engine/qvl_layer.dart';
import '../services/page_ink_store.dart';
import 'letter_highlight.dart';
import '../engine/ink_layout.dart';
import '../engine/qvp_page.dart';
import '../engine/qvp_paint.dart';
import '../engine/tajweed_ink.dart';
import '../tajweed/tajweed_rule.dart';
import '../tajweed/tajweed_settings.dart';

/// The colours the ink of one layout is drawn with.
///
/// With [tajweed] on, letters, marks and dots that carry a tajweed rule are
/// drawn in the colour of that rule (see `TajweedRule`), light or dark
/// according to [isDark], with the user's `TajweedSettings` applied.
class InkPalette {
  /// Colour of letters.
  final Color ink;

  /// Colour of the ayah marker ornament.
  final Color marker;

  /// Whether tajweed rule colours are drawn.
  final bool tajweed;

  /// Whether the page is dark (picks the dark rule colours).
  final bool isDark;

  /// The `TajweedSettings.revision` the palette was made under.
  final int settingsRevision;

  /// Creates an [InkPalette].
  const InkPalette({
    required this.ink,
    required this.marker,
    this.tajweed = false,
    this.isDark = false,
    this.settingsRevision = 0,
  });

  /// The palette for light or dark pages. [family] switches tajweed colouring
  /// on (the parameter keeps its old name).
  factory InkPalette.resolve({
    required Color ink,
    required bool isDark,
    required bool family,
    Color? markerColor,
    Color? markerDarkColor,
  }) {
    Color pick(int light, int dark) => Color(isDark ? dark : light);
    return InkPalette(
      ink: ink,
      marker: (isDark ? (markerDarkColor ?? markerColor) : markerColor) ??
          pick(0xFF1E8E6E, 0xFF4DB6AC),
      tajweed: family,
      isDark: isDark,
      settingsRevision: TajweedSettings.instance.revision,
    );
  }

  /// The colour of [rule] on this palette.
  Color ruleColor(TajweedRule rule) =>
      TajweedSettings.instance.colorOf(rule, isDark: isDark);

  @override
  bool operator ==(Object other) =>
      other is InkPalette &&
      other.ink == ink &&
      other.marker == marker &&
      other.tajweed == tajweed &&
      other.isDark == isDark &&
      other.settingsRevision == settingsRevision;

  @override
  int get hashCode =>
      Object.hash(ink, marker, tajweed, isDark, settingsRevision);
}

/// A background rectangle behind part of a layout.
class InkBand {
  /// The rectangle in layout units.
  final Rect rect;

  /// Its colour.
  final Color color;

  /// Creates an [InkBand].
  const InkBand(this.rect, this.color);
}

class _InkPainter extends CustomPainter {
  final InkLayout layout;
  final double scale;
  final InkPalette palette;
  final List<Color?> wordColors;
  final List<InkBand> bands;

  /// Letter highlights (may be empty).
  final List<LetterHighlight> letterHighlights;

  /// Highlights per layout word index.
  late final Map<int, List<LetterHighlight>> _byWord = _group();

  Map<int, List<LetterHighlight>> _group() {
    if (letterHighlights.isEmpty) return const {};
    final byKey = <int, List<LetterHighlight>>{};
    for (final h in letterHighlights) {
      byKey
          .putIfAbsent(_wordKey(h.surah, h.ayah, h.wordIndex + 1), () => [])
          .add(h);
    }
    final out = <int, List<LetterHighlight>>{};
    for (var i = 0; i < layout.words.length; i++) {
      final w = layout.words[i].word;
      final list = byKey[_wordKey(w.surah, w.ayah, w.word)];
      if (list != null) out[i] = list;
    }
    return out;
  }

  static int _wordKey(int s, int a, int w) => (s * 1000 + a) * 1000 + w;

  /// True when a custom marker widget replaces the printed medallion.
  final bool hideMarkers;

  /// A bitmap of this exact drawing, when one has been captured. It is drawn
  /// instead of the ~1000 vector paths of a page.
  final ui.Image? image;
  final double pixelRatio;

  /// Tajweed settings revision this drawing was made with.
  final int revision = TajweedSettings.instance.revision;

  _InkPainter(
    this.layout,
    this.scale,
    this.palette,
    this.wordColors,
    this.bands, {
    this.image,
    this.pixelRatio = 1,
    this.hideMarkers = false,
    this.letterHighlights = const [],
  });

  /// Whether [other] draws the same picture.
  bool sameDrawing(_InkPainter other) =>
      other.layout == layout &&
      other.scale == scale &&
      other.pixelRatio == pixelRatio &&
      other.revision == revision &&
      other.palette == palette &&
      other.hideMarkers == hideMarkers &&
      _sameLetters(other.letterHighlights, letterHighlights) &&
      other.bands.length == bands.length &&
      _sameColors(other.wordColors, wordColors) &&
      _sameBands(other.bands, bands);

  @override
  void paint(Canvas canvas, Size size) {
    final img = image;
    if (img != null) {
      // The bitmap holds a margin around the layout box (see
      // [InkLayoutView.bleedX]/[InkLayoutView.bleedY]): tall signs hang
      // outside the printed line's band and must not be cut at its edge.
      final px = InkLayoutView.bleedX * scale,
          py = InkLayoutView.bleedY * scale;
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromLTWH(
          -px,
          -py,
          img.width / pixelRatio,
          img.height / pixelRatio,
        ),
        Paint()..filterQuality = FilterQuality.low,
      );
      return;
    }
    paintVector(canvas, size);
  }

  void _letterBoxes(
      Canvas canvas, InkWord w, QvlLayer layer, List<LetterHighlight> hls) {
    final list = layer.wordLetters[w.wordIndex];
    if (list == null) return;
    for (final h in hls) {
      final bg = h.backgroundColor;
      if (bg == null || h.letterIndex < 0 || h.letterIndex >= list.length) {
        continue;
      }
      final box = letterBox(w.ink, layer, layer.letters[list[h.letterIndex]]);
      if (box == null) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(box.inflate(0.8), const Radius.circular(1.5)),
        Paint()..color = bg,
      );
    }
  }

  void _letterInk(Canvas canvas, InkWord w, QvlLayer layer,
      List<LetterHighlight> hls, Paint paint) {
    final list = layer.wordLetters[w.wordIndex];
    if (list == null) return;
    for (final h in hls) {
      final color = h.color;
      if (color == null || h.letterIndex < 0 || h.letterIndex >= list.length) {
        continue;
      }
      paint.color = color;
      for (final m in layer.letters[list[h.letterIndex]].members) {
        if (h.part == LetterPart.body && !m.isBody) continue;
        if (h.part == LetterPart.marks && m.isBody) continue;
        canvas.drawPath(memberPath(w.ink, layer, m), paint);
      }
    }
  }

  /// Draws every path (what a bitmap is captured from).
  void paintVector(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(scale);
    for (final band in bands) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(band.rect, const Radius.circular(1.5)),
        Paint()..color = band.color,
      );
    }
    final paint = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.fill;
    for (var i = 0; i < layout.words.length; i++) {
      final w = layout.words[i];
      final page = w.ink.page;
      final word = w.word;
      final override = wordColors[i];
      canvas.save();
      canvas.translate(w.dx, w.dy);
      final hls = _byWord[i];
      final layer = hls == null ? null : TajweedInk.layerOf(page);
      if (hls != null && layer != null) {
        _letterBoxes(canvas, w, layer, hls);
      }
      final plan = (palette.tajweed && override == null)
          ? TajweedInk.planFor(page, w.wordIndex)
          : null;
      for (var p = word.firstPath; p < word.firstPath + word.pathCount; p++) {
        final path = page.paths[p];
        final local = p - word.firstPath;
        final outline = w.ink.paths.pathAt(p);
        final cut = plan?.pieces?[local];
        if (cut != null) {
          // The layer divided this outline: draw its pieces, not the whole.
          for (final piece in cut) {
            final pp =
                (piece.built ??= buildOutlinePath(piece.outline)) as ui.Path;
            final rule = piece.rule;
            paint.color = rule != null && override == null
                ? palette.ruleColor(rule)
                : (override ?? palette.ink);
            canvas.drawPath(pp, paint);
          }
          continue;
        }
        paint.color = override ?? palette.ink;
        canvas.drawPath(outline, paint);
        if (plan == null) continue;
        if (path.kind == QvpPathKind.mark) {
          final rule = plan.markRule[local];
          if (rule != null) {
            paint.color = palette.ruleColor(rule);
            canvas.drawPath(outline, paint);
          }
        } else if (path.kind == QvpPathKind.body) {
          final clips = plan.bodyClips[local];
          if (clips == null) continue;
          for (final c in clips) {
            canvas.save();
            canvas.clipRect(
              Rect.fromLTRB(
                c.x0.isFinite ? c.x0 : -1e5,
                c.y0.isFinite ? c.y0 : -1e5,
                c.x1.isFinite ? c.x1 : 1e5,
                c.y1.isFinite ? c.y1 : 1e5,
              ),
            );
            paint.color = palette.ruleColor(c.rule);
            canvas.drawPath(outline, paint);
            canvas.restore();
          }
        }
      }
      if (hls != null && layer != null) {
        _letterInk(canvas, w, layer, hls, paint);
      }
      canvas.restore();
    }
    for (final m in hideMarkers ? const <InkMarker>[] : layout.markers) {
      final page = m.ink.page;
      final d = page.decorations[m.decorationIndex];
      canvas.save();
      canvas.translate(m.dx, m.dy);
      // The digits are authored off-centre in the source data (about 6 units
      // above the ring's middle), so centre their box on the ring's box.
      QvpBox? ring, digits;
      for (var p = d.firstPath; p < d.firstPath + d.pathCount; p++) {
        final b = page.pathBounds(p);
        if (b == null) continue;
        if (page.paths[p].kind == QvpPathKind.ayahNumber) {
          digits = digits == null ? b : digits.union(b);
        } else {
          ring = ring == null ? b : ring.union(b);
        }
      }
      var cdx = 0.0, cdy = 0.0;
      if (ring != null && digits != null) {
        cdx = (ring.left + ring.right - digits.left - digits.right) / 2;
        cdy = (ring.top + ring.bottom - digits.top - digits.bottom) / 2;
      }
      for (var p = d.firstPath; p < d.firstPath + d.pathCount; p++) {
        // Ring and digits share one colour so the marker reads as a single
        // ornament, light or dark (the digits used to take the page ink).
        paint.color = palette.marker;
        final isDigit = page.paths[p].kind == QvpPathKind.ayahNumber;
        if (isDigit) {
          canvas.save();
          canvas.translate(cdx, cdy);
        }
        canvas.drawPath(m.ink.paths.pathAt(p), paint);
        if (isDigit) canvas.restore();
      }
      canvas.restore();
    }
    for (final m in layout.divisions) {
      final page = m.ink.page;
      final d = page.decorations[m.decorationIndex];
      canvas.save();
      canvas.translate(m.dx, m.dy);
      paint.color = palette.marker;
      for (var p = d.firstPath; p < d.firstPath + d.pathCount; p++) {
        canvas.drawPath(m.ink.paths.pathAt(p), paint);
      }
      canvas.restore();
    }
    // The sajdah overline and ۩ are text ink, not marker ink.
    for (final m in layout.sajdahs) {
      final page = m.ink.page;
      final d = page.decorations[m.decorationIndex];
      canvas.save();
      canvas.translate(m.dx, m.dy);
      paint.color = palette.ink;
      for (var p = d.firstPath; p < d.firstPath + d.pathCount; p++) {
        canvas.drawPath(m.ink.paths.pathAt(p), paint);
      }
      canvas.restore();
    }
    // Passage sajdah ink: the ۩ and the overline strokes of a reflowed
    // prostration verse, each stroke stretched to its words' span.
    for (final s in layout.reflowSigns) {
      canvas.save();
      canvas.translate(s.dx, s.dy);
      if (s.kx != 1) canvas.scale(s.kx, 1);
      paint.color = palette.ink;
      canvas.drawPath(s.ink.paths.pathAt(s.pathIndex), paint);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _InkPainter old) =>
      old.image != image || !sameDrawing(old);

  static bool _sameLetters(List<LetterHighlight> a, List<LetterHighlight> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameColors(List<Color?> a, List<Color?> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameBands(List<InkBand> a, List<InkBand> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i].rect != b[i].rect || a[i].color != b[i].color) return false;
    }
    return true;
  }
}

/// What a touch on a layout landed on.
class InkHit {
  /// The surah.
  final int surah;

  /// The ayah.
  final int ayah;

  /// The 1-based word number inside the ayah, or `null` for the marker.
  final int? word;

  /// Creates an [InkHit].
  const InkHit(this.surah, this.ayah, this.word);
}

/// Finds what is under [point] (layout units) using the engine's gap-aware
/// rule.
InkHit? hitTestLayout(InkLayout layout, Offset point) {
  for (final m in layout.markers) {
    if (m.box.left <= point.dx &&
        point.dx <= m.box.right &&
        m.box.top <= point.dy &&
        point.dy <= m.box.bottom) {
      return InkHit(m.surah, m.ayah, null);
    }
  }
  // One band per distinct row so reflowed passages hit-test per row.
  final rows = <int, List<InkWord>>{};
  for (final w in layout.words) {
    final row =
        ((w.box.top + w.box.bottom) / 2 / InkMetrics.standardPitch).floor();
    rows.putIfAbsent(row, () => []).add(w);
  }
  final bands = <LineBand>[];
  for (final e in rows.entries) {
    final words = e.value..sort((a, b) => b.box.right.compareTo(a.box.right));
    bands.add(
      LineBand(
        top: e.key * InkMetrics.standardPitch,
        bottom: (e.key + 1) * InkMetrics.standardPitch,
        words: [
          for (final w in words)
            WordBox(
              left: w.box.left,
              right: w.box.right,
              key: '${w.word.surah}:${w.word.ayah}:${w.word.word}',
            ),
        ],
      ),
    );
  }
  final key = QuranHitTest.gapAwareHit(bands, point.dx, point.dy);
  if (key == null) return null;
  final parts = key.split(':');
  return InkHit(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]));
}

/// Paints an [InkLayout] scaled to its box, with optional touch callbacks.
///
/// The first frames are drawn from the vector paths. Right after that the
/// drawing is captured once into a bitmap, and later frames (swiping,
/// scrolling) only draw that bitmap, so a page with many coloured tajweed
/// letters costs the same to move as a plain one. The bitmap is rebuilt when
/// the drawing changes (a highlight, tajweed settings, dark mode, size).
class InkLayoutView extends StatefulWidget {
  /// Turns the bitmap capture off (the vector paths are always drawn).
  static bool bitmapCache = true;

  /// The layout to draw.
  final InkLayout layout;

  /// Layout units to logical pixels.
  final double scale;

  /// Colours.
  final InkPalette palette;

  /// Per-word colour overrides, parallel to `layout.words`.
  final List<Color?> wordColors;

  /// Background rectangles.
  final List<InkBand> bands;

  /// Letters to highlight (needs the pages' letter layers).
  final List<LetterHighlight> letterHighlights;

  /// Called when a letter is tapped.
  final LetterTapCallback? onLetterTap;

  /// Replaces the printed ayah medallions with widgets, when set.
  final AyahMarkerBuilder? markerBuilder;

  /// Called on a tap.
  final void Function(InkHit hit)? onTap;

  /// Called on a long press.
  final void Function(InkHit hit, LongPressStartDetails details)? onLongPress;

  /// Margin, in page units, kept around the layout box in the cached bitmap
  /// (about 17,000 words of the mushaf have a sign that leaves their line's
  /// band, up to 11 units above and 9 below).
  static const double bleedX = 6;

  /// See [bleedX].
  static const double bleedY = 14;

  /// Creates an [InkLayoutView].
  const InkLayoutView({
    super.key,
    required this.layout,
    required this.scale,
    required this.palette,
    required this.wordColors,
    this.bands = const [],
    this.markerBuilder,
    this.letterHighlights = const [],
    this.onLetterTap,
    this.onTap,
    this.onLongPress,
  });

  @override
  State<InkLayoutView> createState() => _InkLayoutViewState();
}

class _InkLayoutViewState extends State<InkLayoutView> {
  ui.Image? _image;
  _InkPainter? _captured;
  bool _scheduled = false;

  void _reportLetter(
      InkLayout layout, Offset p, InkHit hit, LetterTapCallback cb) {
    for (final w in layout.words) {
      final x = w.word;
      if (x.surah != hit.surah || x.ayah != hit.ayah || x.word != hit.word) {
        continue;
      }
      final layer = TajweedInk.layerOf(w.ink.page);
      if (layer == null) return;
      final k = letterAt(w.ink, layer, w.wordIndex, p.dx - w.dx);
      if (k < 0) return;
      final list = layer.wordLetters[w.wordIndex]!;
      cb(hit.surah, hit.ayah, hit.word! - 1, k,
          String.fromCharCode(layer.letters[list[k]].text));
      return;
    }
  }

  void _ensureLayers() {
    if (widget.letterHighlights.isEmpty && widget.onLetterTap == null) return;
    final pages = <int>{};
    for (final w in widget.layout.words) {
      if (TajweedInk.layerOf(w.ink.page) == null) pages.add(w.ink.number);
    }
    for (final n in pages) {
      PageInkStore.instance.ensureLayer(n).then((_) {
        if (mounted) setState(() {});
      }, onError: (Object _) {});
    }
  }

  @override
  void initState() {
    super.initState();
    _ensureLayers();
  }

  @override
  void didUpdateWidget(covariant InkLayoutView old) {
    super.didUpdateWidget(old);
    if (old.layout != widget.layout ||
        old.letterHighlights != widget.letterHighlights) {
      _ensureLayers();
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    _image = null;
    super.dispose();
  }

  void _scheduleCapture(_InkPainter wanted, Size size) {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      try {
        final px = InkLayoutView.bleedX * wanted.scale;
        final py = InkLayoutView.bleedY * wanted.scale;
        final w = ((size.width + 2 * px) * wanted.pixelRatio).ceil();
        final h = ((size.height + 2 * py) * wanted.pixelRatio).ceil();
        if (w < 1 || h < 1 || w * h > 4096 * 4096) return;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.scale(wanted.pixelRatio);
        canvas.translate(px, py);
        wanted.paintVector(canvas, size);
        final picture = recorder.endRecording();
        final image = picture.toImageSync(w, h);
        picture.dispose();
        setState(() {
          _image?.dispose();
          _image = image;
          _captured = wanted;
        });
      } catch (_) {
        // No bitmap: the vector paths keep being drawn.
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final widget = this.widget;
    final size = Size(
      widget.layout.width * widget.scale,
      widget.layout.height * widget.scale,
    );
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final plain = _InkPainter(
      widget.layout,
      widget.scale,
      widget.palette,
      widget.wordColors,
      widget.bands,
      pixelRatio: ratio,
      hideMarkers: widget.markerBuilder != null,
      letterHighlights: widget.letterHighlights,
    );
    _InkPainter painter = plain;
    if (InkLayoutView.bitmapCache) {
      final captured = _captured;
      if (_image != null && captured != null && captured.sameDrawing(plain)) {
        painter = _InkPainter(
          widget.layout,
          widget.scale,
          widget.palette,
          widget.wordColors,
          widget.bands,
          image: _image,
          pixelRatio: ratio,
          hideMarkers: widget.markerBuilder != null,
          letterHighlights: widget.letterHighlights,
        );
      } else {
        _scheduleCapture(plain, size);
      }
    }
    Widget child = CustomPaint(size: size, painter: painter);
    final builder = widget.markerBuilder;
    if (builder != null) {
      final sc = widget.scale;
      child = SizedBox(
        width: size.width,
        height: size.height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            child,
            for (final m in widget.layout.markers)
              Positioned(
                left: (m.box.left + m.box.right) / 2 * sc,
                top: (m.box.top + m.box.bottom) / 2 * sc,
                child: FractionalTranslation(
                  translation: const Offset(-0.5, -0.5),
                  child: Builder(
                    builder: (ctx) => builder(
                      ctx,
                      AyahMarkerInfo(
                        surah: m.surah,
                        ayah: m.ayah,
                        size: Size(
                              m.box.right - m.box.left,
                              m.box.bottom - m.box.top,
                            ) *
                            sc,
                        isDark: widget.palette.isDark,
                        color: widget.palette.marker,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    if (widget.onTap != null ||
        widget.onLongPress != null ||
        widget.onLetterTap != null) {
      final layout = widget.layout;
      final scale = widget.scale;
      child = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapUp: (widget.onTap == null && widget.onLetterTap == null)
            ? null
            : (d) {
                final hit = hitTestLayout(layout, d.localPosition / scale);
                if (hit == null) return;
                widget.onTap?.call(hit);
                final cb = widget.onLetterTap;
                if (cb != null && hit.word != null) {
                  _reportLetter(layout, d.localPosition / scale, hit, cb);
                }
              },
        onLongPressStart: widget.onLongPress == null
            ? null
            : (d) {
                final hit = hitTestLayout(layout, d.localPosition / scale);
                if (hit != null) widget.onLongPress!(hit, d);
              },
        child: child,
      );
    }
    return child;
  }
}
