import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:qvp_flutter/qvp_flutter.dart';
import '../core/app_state.dart';
import '../ui/widgets/tap_here_label.dart';

/// What the pages of the Mushaf follow. A change repaints only the thin layer
/// that shows it: no widget is rebuilt and the text is not drawn again.
class MushafLive {
  MushafLive(TickerProvider vsync);

  /// The page the reader is on.
  final ValueNotifier<int> page = ValueNotifier(1);

  /// The first and last page on screen, and whether the pager is at rest.
  final ValueNotifier<({int first, int last, bool atRest})> window =
      ValueNotifier((first: 1, last: 1, atRest: true));

  /// The selected ayah and, while someone recites, its current word (from 0).
  final ValueNotifier<({int surah, int ayah, int? word})?> cursor =
      ValueNotifier(null);

  /// The words of the current page that wear a "Tap here" badge.
  final ValueNotifier<List<int>> badges = ValueNotifier(const []);

  void dispose() {
    for (final value in [page, window, cursor, badges]) {
      value.dispose();
    }
  }
}

extension MushafPageRects on QvpPage {
  /// Where [word] is, in the page's layout coordinates.
  Rect wordRect(int word) {
    final box = wordBoundsView(word);
    return Rect.fromLTRB(box.x0, box.y0, box.x1, box.y1);
  }
}

/// A layer over or under the text of [page], drawn in the page's own layout
/// coordinates.
abstract class MushafLayer extends CustomPainter {
  MushafLayer(
    this.page,
    this.view,
    this.live,
    this.colors,
    List<Listenable> follows,
  ) : super(repaint: Listenable.merge([view, ...follows]));

  final QvpPage page;
  final QvpViewController view;
  final MushafLive live;
  final ThemeColors colors;

  void paintPage(Canvas canvas, QvpLayout layout);

  @override
  void paint(Canvas canvas, Size size) {
    final layout = page.currentLayout;
    if (page.isDisposed || layout == null) return;
    canvas.save();
    canvas.translate(view.offsetX, view.offsetY);
    canvas.scale(view.scale);
    paintPage(canvas, layout);
    canvas.restore();
  }

  @override
  bool shouldRepaint(MushafLayer old) =>
      old.page != page || old.live != live || old.colors != colors;
}

/// One line of an ayah: its band, its word numbers from right to left, and the
/// edges between them ([edges] has one more entry than [words]).
typedef _AyahLine = ({Rect band, List<int> words, List<double> edges});

/// Under the text: the cards behind the surah titles, and the bands of the
/// selected ayah and its current word.
class MushafUnderlay extends MushafLayer {
  MushafUnderlay(
    QvpPage page,
    QvpViewController view,
    MushafLive live,
    ThemeColors colors,
  ) : super(page, view, live, colors, [live.cursor]);

  static const Radius _corner = Radius.circular(1.5);

  /// The lines last drawn: the current word moves many times over one ayah.
  List<_AyahLine> _lines = const [];
  (QvpLayout, int, int)? _linesOf;

  @override
  void paintPage(Canvas canvas, QvpLayout layout) {
    final bool isDark = AppState.instance.isDarkMode;
    final card = Paint()
      ..color = colors.surfaceHigh.withValues(alpha: isDark ? 0.85 : 1);
    final border = Paint()
      ..color = colors.gold.withValues(alpha: isDark ? 0.20 : 0.30)
      ..strokeWidth = 0.8;
    for (final h in page.surahHeadersView()) {
      final rect = Rect.fromLTRB(h.x0, h.y0, h.x1, h.y1);
      canvas.drawRect(rect, card);
      canvas.drawLine(rect.topLeft, rect.topRight, border);
      canvas.drawLine(rect.bottomLeft, rect.bottomRight, border);
    }

    final cursor = live.cursor.value;
    if (cursor == null) return;
    final key = (layout, cursor.surah, cursor.ayah);
    if (_linesOf != key) {
      _linesOf = key;
      _lines = _linesOfAyah(cursor.surah, cursor.ayah);
    }

    final palette = QuranHighlightPalette.fromTheme(
      colors: colors,
      isDark: isDark,
    );
    final fill = Paint();
    for (final (:band, :words, :edges) in _lines) {
      void part(double left, double right, Color color) {
        if (right <= left) return;
        final start = left == band.left ? _corner : Radius.zero;
        final end = right == band.right ? _corner : Radius.zero;
        canvas.drawRRect(
          RRect.fromLTRBAndCorners(
            left,
            band.top,
            right,
            band.bottom,
            topLeft: start,
            bottomLeft: start,
            topRight: end,
            bottomRight: end,
          ),
          fill..color = color,
        );
      }

      final int word = words.indexOf((cursor.word ?? -1) + 1);
      if (word < 0) {
        part(band.left, band.right, palette.activeAyahBand);
      } else {
        part(band.left, edges[word + 1], palette.activeAyahBand);
        part(edges[word + 1], edges[word], palette.leadWordBand);
        part(edges[word], band.right, palette.activeAyahBand);
      }
    }
  }

  /// The bands are as high as the engine's line slots, so those of one ayah meet
  /// between the lines and fill one shape.
  List<_AyahLine> _linesOfAyah(int surah, int ayah) {
    final words = [
      for (final w in page.words)
        if (w.surah == surah && w.ayah == ayah) w,
    ];
    if (words.isEmpty) return const [];
    final bands = page.wordBandsView(
      [for (final w in words) w.index],
      padX: 0,
      padY: 0,
    );
    return [
      for (final band in bands)
        () {
          final onLine = [
            for (final w in words)
              if (w.lineIndex == band.line) w,
          ];
          final rects = [for (final w in onLine) page.wordRect(w.index)];
          return (
            band: Rect.fromLTRB(band.x0, band.y0, band.x1, band.y1),
            words: [for (final w in onLine) w.word],
            edges: [
              band.x1,
              for (int i = 1; i < rects.length; i++)
                (rects[i - 1].left + rects[i].right) / 2,
              band.x0,
            ],
          );
        }(),
    ];
  }
}

/// Over the text: the static rings of the ayah numbers and the "Tap here" badges.
class MushafOverlay extends MushafLayer {
  MushafOverlay(
    QvpPage page,
    QvpViewController view,
    MushafLive live,
    ThemeColors colors,
  ) : super(page, view, live, colors, [live.badges, live.page]);

  @override
  void paintPage(Canvas canvas, QvpLayout layout) {
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = AppState.instance.isDarkMode
          ? colors.textSecondary.withValues(alpha: 0.30)
          : colors.muted.withValues(alpha: 0.35);

    for (final m in page.ayahMarksView()) {
      canvas.drawCircle(Offset(m.cx, m.cy), m.r * 0.80, ring);
    }
    if (live.page.value == page.page) _paintBadges(canvas, layout.contentW);
  }

  /// "Tap here" under each yellow word of [MushafLive.badges]. Badges on one line
  /// are pushed apart, then back inside the page.
  void _paintBadges(Canvas canvas, double pageWidth) {
    if (live.badges.value.isEmpty) return;
    const double gap = 2, margin = 4;
    final label = TapHereLabel.of(colors.onPrimary);
    final double width = label.width;
    final double height = (label.height + 2).roundToDouble();
    final fill = Paint()..color = colors.gold;

    final byLine = <int, List<Rect>>{};
    for (final word in live.badges.value) {
      (byLine[page.words[word].line] ??= []).add(page.wordRect(word));
    }
    for (final words in byLine.values) {
      words.sort((a, b) => a.center.dx.compareTo(b.center.dx));
      final lefts = [for (final w in words) w.center.dx - width / 2];
      for (int i = 1; i < lefts.length; i++) {
        final double overlap = lefts[i - 1] + width + gap - lefts[i];
        if (overlap <= 0) continue;
        lefts[i - 1] -= overlap / 2;
        lefts[i] += overlap / 2;
      }
      for (int i = 1; i < lefts.length; i++) {
        lefts[i] = math.max(lefts[i], lefts[i - 1] + width + gap);
      }
      double shift = math.min(0, pageWidth - margin - width - lefts.last);
      shift = math.max(shift, margin - lefts.first);
      for (int i = 0; i < lefts.length; i++) {
        final at = Offset(
          (lefts[i] + shift).roundToDouble(),
          (words[i].bottom + 3).roundToDouble(),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            at & Size(width, height),
            const Radius.circular(4),
          ),
          fill,
        );
        label.paint(canvas, at + const Offset(0, 1));
      }
    }
  }
}
