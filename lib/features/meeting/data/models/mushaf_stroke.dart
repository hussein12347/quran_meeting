import 'dart:ui';

enum MushafDrawTool { pen, highlighter, eraser }

/// A normalized drawing stroke on a specific Mushaf page (coordinates 0.0..1.0).
class MushafStroke {
  const MushafStroke({
    required this.id,
    required this.page,
    required this.tool,
    required this.colorValue,
    required this.strokeWidth,
    required this.points,
  });

  final String id;
  final int page;
  final MushafDrawTool tool;
  final int colorValue;
  final double strokeWidth;
  final List<Offset> points;

  Color get color => Color(colorValue);

  MushafStroke copyWith({List<Offset>? points}) {
    return MushafStroke(
      id: id,
      page: page,
      tool: tool,
      colorValue: colorValue,
      strokeWidth: strokeWidth,
      points: points ?? this.points,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'page': page,
    'tool': tool.name,
    'colorValue': colorValue,
    'strokeWidth': strokeWidth,
    'points': [
      for (final p in points) [p.dx, p.dy],
    ],
  };

  factory MushafStroke.fromJson(Map<String, dynamic> json) {
    final toolStr = json['tool']?.toString() ?? 'pen';
    final tool = MushafDrawTool.values.firstWhere(
      (t) => t.name == toolStr,
      orElse: () => MushafDrawTool.pen,
    );
    final rawPoints = json['points'];
    final points = <Offset>[];
    if (rawPoints is List) {
      for (final pair in rawPoints) {
        if (pair is List && pair.length >= 2) {
          final x = (pair[0] as num?)?.toDouble();
          final y = (pair[1] as num?)?.toDouble();
          if (x != null && y != null) {
            points.add(Offset(x, y));
          }
        }
      }
    }
    return MushafStroke(
      id: json['id']?.toString() ?? '',
      page: (json['page'] as num?)?.toInt() ?? 1,
      tool: tool,
      colorValue: (json['colorValue'] as num?)?.toInt() ?? 0xFFEF4444,
      strokeWidth: (json['strokeWidth'] as num?)?.toDouble() ?? 3.5,
      points: points,
    );
  }
}

