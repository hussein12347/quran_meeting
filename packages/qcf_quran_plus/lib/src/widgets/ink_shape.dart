import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../engine/qvp_page.dart';
import '../engine/qvp_paint.dart';

/// Draws a run of paths of an [InkPage] (a surah title, the basmalah)
/// scaled to [width], keeping the ink's own aspect ratio.
class InkShape extends StatelessWidget {
  /// The page holding the paths.
  final InkPage ink;

  /// Index of the first path.
  final int firstPath;

  /// Number of paths.
  final int pathCount;

  /// Fill colour.
  final Color color;

  /// Drawn width.
  final double width;

  /// Optional height limit; the shape shrinks (keeping its aspect ratio) so
  /// it fits inside both [width] and [maxHeight].
  final double? maxHeight;

  /// Optional clip, in ink coordinates: only the part of the paths inside
  /// this rectangle is drawn, and the shape is sized to the clipped result.
  ///
  /// Used to split ink the page data merged into one outline, such as the
  /// stray title hamza inside the basmalah of pages 77, 282 and 428.
  final ui.Rect? clipRect;

  /// Creates an [InkShape].
  const InkShape({
    super.key,
    required this.ink,
    required this.firstPath,
    required this.pathCount,
    required this.color,
    required this.width,
    this.maxHeight,
    this.clipRect,
  });

  /// The paths this shape draws, clipped when [clipRect] is set.
  List<ui.Path> effectivePaths() {
    final rect = clipRect;
    final out = <ui.Path>[];
    for (var p = firstPath; p < firstPath + pathCount; p++) {
      final path = ink.paths.pathAt(p);
      if (rect == null) {
        out.add(path);
      } else {
        out.add(ui.Path.combine(
          ui.PathOperation.intersect,
          path,
          ui.Path()..addRect(rect),
        ));
      }
    }
    return out;
  }

  /// The union bounds of [paths], or null when empty.
  static ui.Rect? boundsOf(List<ui.Path> paths) {
    ui.Rect? box;
    for (final path in paths) {
      final b = path.getBounds();
      if (b.isEmpty) continue;
      box = box == null ? b : box.expandToInclude(b);
    }
    return box;
  }

  QvpBox? get _bounds {
    QvpBox? box;
    for (var p = firstPath; p < firstPath + pathCount; p++) {
      final b = ink.page.pathBounds(p);
      if (b == null) continue;
      box = box == null ? b : box.union(b);
    }
    return box;
  }

  @override
  Widget build(BuildContext context) {
    if (clipRect != null) {
      final paths = effectivePaths();
      final box = boundsOf(paths);
      if (box == null || box.width <= 0) return const SizedBox.shrink();
      var scale = width / box.width;
      if (maxHeight != null && box.height * scale > maxHeight!) {
        scale = maxHeight! / box.height;
      }
      return CustomPaint(
        size: Size(box.width * scale, box.height * scale),
        painter: _PathsPainter(paths, color, box, scale),
      );
    }
    final box = _bounds;
    if (box == null || box.width <= 0) return const SizedBox.shrink();
    var scale = width / box.width;
    if (maxHeight != null && box.height * scale > maxHeight!) {
      scale = maxHeight! / box.height;
    }
    return CustomPaint(
      size: Size(box.width * scale, box.height * scale),
      painter: _ShapePainter(ink, firstPath, pathCount, color, box, scale),
    );
  }
}

class _ShapePainter extends CustomPainter {
  final InkPage ink;
  final int first;
  final int count;
  final Color color;
  final QvpBox box;
  final double scale;

  _ShapePainter(
    this.ink,
    this.first,
    this.count,
    this.color,
    this.box,
    this.scale,
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(scale);
    canvas.translate(-box.left, -box.top);
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;
    for (var p = first; p < first + count; p++) {
      canvas.drawPath(ink.paths.pathAt(p), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ShapePainter old) =>
      old.ink != ink ||
      old.first != first ||
      old.count != count ||
      old.color != color ||
      old.scale != scale;
}

class _PathsPainter extends CustomPainter {
  final List<ui.Path> paths;
  final Color color;
  final ui.Rect box;
  final double scale;

  _PathsPainter(this.paths, this.color, this.box, this.scale);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(scale);
    canvas.translate(-box.left, -box.top);
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;
    for (final path in paths) {
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PathsPainter old) =>
      old.paths != paths || old.color != color || old.scale != scale;
}
