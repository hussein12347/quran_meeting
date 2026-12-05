/// Turns decoded QVP outlines into Flutter [ui.Path]s and paints pages.
///
/// The engine's wrappers all do the same job: take the outlines the core
/// decoded and draw them with the platform's own canvas. This is the Flutter
/// one, written on [ui.Path].
library;

import 'dart:ui' as ui;

import 'qvp_page.dart';

/// Builds a [ui.Path] from [outline].
ui.Path buildOutlinePath(QvpOutline outline, {bool evenOdd = false}) {
  final path = ui.Path()
    ..fillType = evenOdd ? ui.PathFillType.evenOdd : ui.PathFillType.nonZero;
  final ops = outline.ops;
  final pts = outline.points;
  var p = 0;
  var open = false;
  for (var i = 0; i < ops.length; i++) {
    switch (ops[i]) {
      case QvpOp.move:
        path.moveTo(pts[p], pts[p + 1]);
        p += 2;
        open = true;
      case QvpOp.line:
        path.lineTo(pts[p], pts[p + 1]);
        p += 2;
      case QvpOp.quad:
        path.quadraticBezierTo(pts[p], pts[p + 1], pts[p + 2], pts[p + 3]);
        p += 4;
      default:
        path.cubicTo(
          pts[p],
          pts[p + 1],
          pts[p + 2],
          pts[p + 3],
          pts[p + 4],
          pts[p + 5],
        );
        p += 6;
    }
    if (outline.closeAfter[i] == 1 && open) path.close();
  }
  return path;
}

/// Caches the [ui.Path] of every path of one [QvpPage].
class QvpPathCache {
  /// The page the paths belong to.
  final QvpPage page;
  final List<ui.Path?> _paths;

  /// Creates a cache for [page].
  QvpPathCache(this.page)
      : _paths = List<ui.Path?>.filled(page.paths.length, null);

  /// The path at [index], built on first use.
  ui.Path pathAt(int index) {
    final path = page.paths[index];
    return _paths[index] ??= buildOutlinePath(
      path.outline,
      evenOdd: path.evenOdd,
    );
  }
}

/// A decoded page together with its lazily built [ui.Path]s: what widgets
/// hold on to and what the page store caches.
class InkPage {
  /// The decoded page tables.
  final QvpPage page;

  /// The path cache of [page].
  final QvpPathCache paths;

  /// Creates an [InkPage] for [page].
  InkPage(this.page) : paths = QvpPathCache(page);

  /// The page number.
  int get number => page.number;
}
