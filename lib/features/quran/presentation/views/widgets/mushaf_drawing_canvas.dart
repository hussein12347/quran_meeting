import 'package:flutter/material.dart';
import 'package:quran_meeting/features/meeting/data/models/mushaf_stroke.dart';

/// Interactive normalized-coordinate drawing layer rendered over a Mushaf page.
class MushafDrawingCanvas extends StatefulWidget {
  const MushafDrawingCanvas({
    super.key,
    required this.page,
    required this.strokes,
    required this.isInteractive,
    this.activeTool = MushafDrawTool.pen,
    this.activeColor = const Color(0xFFEF4444),
    this.strokeWidth = 3.5,
    this.onStrokeCompleted,
    this.onStrokeErased,
  });

  final int page;
  final List<MushafStroke> strokes;
  final bool isInteractive;
  final MushafDrawTool activeTool;
  final Color activeColor;
  final double strokeWidth;
  final ValueChanged<MushafStroke>? onStrokeCompleted;
  final ValueChanged<String>? onStrokeErased;

  @override
  State<MushafDrawingCanvas> createState() => _MushafDrawingCanvasState();
}

class _MushafDrawingCanvasState extends State<MushafDrawingCanvas> {
  List<Offset>? _draftPoints;
  final Set<String> _erasedInDrag = {};

  Offset _normalize(Offset local, Size size) {
    if (size.width <= 0 || size.height <= 0) return Offset.zero;
    return Offset(
      (local.dx / size.width).clamp(0.0, 1.0),
      (local.dy / size.height).clamp(0.0, 1.0),
    );
  }

  void _eraseAt(Offset normalized, Size size) {
    const hitRadiusPx = 18.0;
    for (final stroke in widget.strokes) {
      if (stroke.page != widget.page || _erasedInDrag.contains(stroke.id)) {
        continue;
      }
      for (final pt in stroke.points) {
        final dx = (pt.dx - normalized.dx) * size.width;
        final dy = (pt.dy - normalized.dy) * size.height;
        if (dx * dx + dy * dy <= hitRadiusPx * hitRadiusPx) {
          _erasedInDrag.add(stroke.id);
          widget.onStrokeErased?.call(stroke.id);
          return;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pageStrokes = widget.strokes
        .where((s) => s.page == widget.page)
        .toList(growable: false);

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final painter = CustomPaint(
          painter: _MushafStrokesPainter(
            strokes: pageStrokes,
            draftPoints: _draftPoints,
            draftTool: widget.activeTool,
            draftColor: widget.activeColor,
            draftWidth: widget.strokeWidth,
          ),
          size: Size.infinite,
        );

        if (!widget.isInteractive) {
          return IgnorePointer(child: painter);
        }

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onPanStart: (details) {
            final norm = _normalize(details.localPosition, size);
            if (widget.activeTool == MushafDrawTool.eraser) {
              _erasedInDrag.clear();
              _eraseAt(norm, size);
              return;
            }
            setState(() => _draftPoints = [norm]);
          },
          onPanUpdate: (details) {
            final norm = _normalize(details.localPosition, size);
            if (widget.activeTool == MushafDrawTool.eraser) {
              _eraseAt(norm, size);
              return;
            }
            if (_draftPoints == null) return;
            setState(() => _draftPoints!.add(norm));
          },
          onPanEnd: (_) {
            if (widget.activeTool == MushafDrawTool.eraser) {
              _erasedInDrag.clear();
              return;
            }
            final pts = _draftPoints;
            setState(() => _draftPoints = null);
            if (pts == null || pts.isEmpty) return;
            final stroke = MushafStroke(
              id: 's_${DateTime.now().microsecondsSinceEpoch}',
              page: widget.page,
              tool: widget.activeTool,
              colorValue: widget.activeColor.toARGB32(),
              strokeWidth: widget.activeTool == MushafDrawTool.highlighter
                  ? widget.strokeWidth * 4.2
                  : widget.strokeWidth,
              points: pts,
            );
            widget.onStrokeCompleted?.call(stroke);
          },
          child: painter,
        );
      },
    );
  }
}

class _MushafStrokesPainter extends CustomPainter {
  _MushafStrokesPainter({
    required this.strokes,
    required this.draftPoints,
    required this.draftTool,
    required this.draftColor,
    required this.draftWidth,
  });

  final List<MushafStroke> strokes;
  final List<Offset>? draftPoints;
  final MushafDrawTool draftTool;
  final Color draftColor;
  final double draftWidth;

  void _paintStroke(
    Canvas canvas,
    Size size,
    List<Offset> points,
    MushafDrawTool tool,
    Color color,
    double width,
  ) {
    if (points.isEmpty) return;
    final isHighlighter = tool == MushafDrawTool.highlighter;
    final paint = Paint()
      ..color = isHighlighter ? color.withValues(alpha: 0.32) : color
      ..strokeWidth = isHighlighter ? width : width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (points.length == 1) {
      final p = Offset(points.first.dx * size.width, points.first.dy * size.height);
      canvas.drawCircle(p, paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
      return;
    }

    final path = Path()
      ..moveTo(points.first.dx * size.width, points.first.dy * size.height);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx * size.width, points[i].dy * size.height);
    }
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      _paintStroke(canvas, size, s.points, s.tool, s.color, s.strokeWidth);
    }
    if (draftPoints != null && draftTool != MushafDrawTool.eraser) {
      _paintStroke(
        canvas,
        size,
        draftPoints!,
        draftTool,
        draftColor,
        draftTool == MushafDrawTool.highlighter
            ? draftWidth * 4.2
            : draftWidth,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MushafStrokesPainter oldDelegate) => true;
}

