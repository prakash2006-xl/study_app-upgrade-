import 'dart:math';
import 'package:flutter/material.dart';
import 'package:perfect_freehand/perfect_freehand.dart';

/// Supported drawing, writing, and coloring brush engines.
enum BrushKind {
  fountainPen,
  ballpoint,
  calligraphy,
  pencil,
  marker,
  highlighter,
  crayon,
  charcoal,
  watercolor,
  airbrush,
  neonGlow,
  dashedPen,
  fillBrush,
  eraser,
}

enum BrushCategory { writing, coloring, artistic, eraser }

class BrushMeta {
  final BrushKind kind;
  final String label;
  final IconData icon;
  final BrushCategory category;
  final double defaultSize;
  final double defaultOpacity;

  const BrushMeta({
    required this.kind,
    required this.label,
    required this.icon,
    required this.category,
    required this.defaultSize,
    required this.defaultOpacity,
  });
}

const List<BrushMeta> kBrushCatalog = [
  BrushMeta(
    kind: BrushKind.fountainPen,
    label: 'Fountain Pen',
    icon: Icons.edit,
    category: BrushCategory.writing,
    defaultSize: 4.0,
    defaultOpacity: 1.0,
  ),
  BrushMeta(
    kind: BrushKind.ballpoint,
    label: 'Ballpoint',
    icon: Icons.create,
    category: BrushCategory.writing,
    defaultSize: 2.5,
    defaultOpacity: 1.0,
  ),
  BrushMeta(
    kind: BrushKind.calligraphy,
    label: 'Calligraphy',
    icon: Icons.history_edu,
    category: BrushCategory.writing,
    defaultSize: 8.0,
    defaultOpacity: 1.0,
  ),
  BrushMeta(
    kind: BrushKind.pencil,
    label: 'Pencil',
    icon: Icons.draw,
    category: BrushCategory.writing,
    defaultSize: 3.5,
    defaultOpacity: 0.85,
  ),
  BrushMeta(
    kind: BrushKind.dashedPen,
    label: 'Dashed Pen',
    icon: Icons.more_horiz,
    category: BrushCategory.writing,
    defaultSize: 3.0,
    defaultOpacity: 1.0,
  ),
  BrushMeta(
    kind: BrushKind.marker,
    label: 'Marker',
    icon: Icons.format_paint,
    category: BrushCategory.coloring,
    defaultSize: 12.0,
    defaultOpacity: 0.9,
  ),
  BrushMeta(
    kind: BrushKind.highlighter,
    label: 'Highlighter',
    icon: Icons.brush,
    category: BrushCategory.coloring,
    defaultSize: 18.0,
    defaultOpacity: 0.4,
  ),
  BrushMeta(
    kind: BrushKind.crayon,
    label: 'Crayon',
    icon: Icons.gesture,
    category: BrushCategory.coloring,
    defaultSize: 14.0,
    defaultOpacity: 0.85,
  ),
  BrushMeta(
    kind: BrushKind.charcoal,
    label: 'Charcoal',
    icon: Icons.grain,
    category: BrushCategory.artistic,
    defaultSize: 16.0,
    defaultOpacity: 0.75,
  ),
  BrushMeta(
    kind: BrushKind.watercolor,
    label: 'Watercolor',
    icon: Icons.water_drop,
    category: BrushCategory.artistic,
    defaultSize: 24.0,
    defaultOpacity: 0.45,
  ),
  BrushMeta(
    kind: BrushKind.airbrush,
    label: 'Airbrush',
    icon: Icons.blur_on,
    category: BrushCategory.artistic,
    defaultSize: 22.0,
    defaultOpacity: 0.6,
  ),
  BrushMeta(
    kind: BrushKind.neonGlow,
    label: 'Neon Glow',
    icon: Icons.auto_awesome,
    category: BrushCategory.artistic,
    defaultSize: 6.0,
    defaultOpacity: 1.0,
  ),
  BrushMeta(
    kind: BrushKind.fillBrush,
    label: 'Color Fill',
    icon: Icons.format_color_fill,
    category: BrushCategory.coloring,
    defaultSize: 6.0,
    defaultOpacity: 0.75,
  ),
  BrushMeta(
    kind: BrushKind.eraser,
    label: 'Eraser',
    icon: Icons.cleaning_services,
    category: BrushCategory.eraser,
    defaultSize: 18.0,
    defaultOpacity: 1.0,
  ),
];

BrushMeta brushMetaFor(BrushKind kind) {
  return kBrushCatalog.firstWhere(
    (m) => m.kind == kind,
    orElse: () => kBrushCatalog.first,
  );
}

BrushKind? brushKindFromName(String? name) {
  if (name == null) return null;
  for (final kind in BrushKind.values) {
    if (kind.name == name) return kind;
  }
  return null;
}

const Map<String, List<Color>> kCuratedColorPalettes = {
  'Classics & Ink': [
    Color(0xFF111111),
    Color(0xFFFFFFFF),
    Color(0xFF475569),
    Color(0xFFEF4444),
    Color(0xFFF97316),
    Color(0xFFEAB308),
    Color(0xFF22C55E),
    Color(0xFF06B6D4),
    Color(0xFF3B82F6),
    Color(0xFF8B5CF6),
    Color(0xFFEC4899),
  ],
  'Pastels': [
    Color(0xFFFCA5A5),
    Color(0xFFFDBA74),
    Color(0xFFFDE047),
    Color(0xFF86EFAC),
    Color(0xFF67E8F9),
    Color(0xFF93C5FD),
    Color(0xFFC4B5FD),
    Color(0xFFF9A8D4),
    Color(0xFFE2E8F0),
  ],
  'Earth & Nature': [
    Color(0xFF78350F),
    Color(0xFF92400E),
    Color(0xFFB45309),
    Color(0xFF65A30D),
    Color(0xFF15803D),
    Color(0xFF0F766E),
    Color(0xFF1E3A8A),
    Color(0xFF581C87),
  ],
  'Neon & Study': [
    Color(0xFFFF1744),
    Color(0xFFFF9100),
    Color(0xFFFFFF00),
    Color(0xFF00E676),
    Color(0xFF00F5D4),
    Color(0xFF2979FF),
    Color(0xFFD500F9),
    Color(0xFFFF4081),
  ],
};

/// Mixes two colors linearly in ARGB space.
Color mixColors(Color a, Color b, double ratio) {
  return Color.lerp(a, b, ratio.clamp(0.0, 1.0)) ?? a;
}

/// Renders a freehand brush stroke onto [canvas] according to [brushKind].
void paintFreehandBrushStroke({
  required Canvas canvas,
  required List<PointVector> points,
  required Color color,
  required double size,
  required BrushKind brushKind,
}) {
  if (points.isEmpty) return;

  final start = Offset(points.first.x, points.first.y);

  if (brushKind == BrushKind.eraser) {
    final erasePaint = Paint()
      ..color = Colors.transparent
      ..blendMode = BlendMode.clear
      ..strokeWidth = size
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (points.length == 1) {
      canvas.drawCircle(start, size / 2, erasePaint..style = PaintingStyle.fill);
      return;
    }
    final path = _smoothPolylinePath(points);
    canvas.drawPath(path, erasePaint);
    return;
  }

  if (brushKind == BrushKind.fillBrush) {
    if (points.length < 3) {
      canvas.drawCircle(start, size / 2, Paint()..color = color);
      return;
    }
    final path = _smoothPolylinePath(points)..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = max(1.5, size * 0.35)
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
    return;
  }

  if (brushKind == BrushKind.dashedPen) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = size
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    if (points.length == 1) {
      canvas.drawCircle(start, size / 2, paint..style = PaintingStyle.fill);
      return;
    }
    final dashLen = max(6.0, size * 2.2);
    final gapLen = max(4.0, size * 1.6);
    final poly = _smoothPolylinePath(points);
    for (final metric in poly.computeMetrics()) {
      double dist = 0;
      while (dist < metric.length) {
        final next = min(dist + dashLen, metric.length);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist += dashLen + gapLen;
      }
    }
    return;
  }

  if (brushKind == BrushKind.neonGlow) {
    final glowPaint = Paint()
      ..color = color.withValues(alpha: min(1.0, color.a * 0.85))
      ..strokeWidth = size * 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, max(4.0, size * 1.1));
    final corePaint = Paint()
      ..color = Colors.white.withValues(alpha: min(1.0, color.a))
      ..strokeWidth = max(1.5, size * 0.55)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (points.length == 1) {
      canvas.drawCircle(start, size * 1.2, glowPaint..style = PaintingStyle.fill);
      canvas.drawCircle(start, max(1.5, size * 0.3), corePaint..style = PaintingStyle.fill);
      return;
    }
    final path = _smoothPolylinePath(points);
    canvas.drawPath(path, glowPaint);
    canvas.drawPath(path, corePaint);
    return;
  }

  if (brushKind == BrushKind.watercolor) {
    final washPaint = Paint()
      ..color = color.withValues(alpha: (color.a * 0.45).clamp(0.08, 0.65))
      ..strokeWidth = size * 1.15
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, max(3.0, size * 0.35));
    final edgePaint = Paint()
      ..color = color.withValues(alpha: (color.a * 0.25).clamp(0.05, 0.35))
      ..strokeWidth = size * 1.35
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (points.length == 1) {
      canvas.drawCircle(start, size * 0.65, washPaint..style = PaintingStyle.fill);
      return;
    }
    final path = _smoothPolylinePath(points);
    canvas.drawPath(path, edgePaint);
    canvas.drawPath(path, washPaint);
    return;
  }

  if (brushKind == BrushKind.airbrush) {
    final rand = Random((points.first.x * 31 + points.first.y * 17).round());
    final dotPaint = Paint()..style = PaintingStyle.fill;
    final radius = max(4.0, size * 0.7);
    final dotsPerStep = max(6, (size * 0.8).round());
    for (final pt in points) {
      for (int i = 0; i < dotsPerStep; i++) {
        final angle = rand.nextDouble() * 2 * pi;
        final dist = pow(rand.nextDouble(), 0.75) * radius;
        final dx = pt.x + cos(angle) * dist;
        final dy = pt.y + sin(angle) * dist;
        final falloff = (1.0 - dist / radius).clamp(0.15, 1.0);
        dotPaint.color = color.withValues(alpha: (color.a * 0.35 * falloff).clamp(0.04, 0.6));
        canvas.drawCircle(Offset(dx, dy), max(0.8, size * 0.08), dotPaint);
      }
    }
    return;
  }

  if (brushKind == BrushKind.crayon || brushKind == BrushKind.charcoal || brushKind == BrushKind.pencil) {
    final rand = Random((points.first.x * 13 + points.first.y * 29).round());
    final grainCount = brushKind == BrushKind.pencil ? 3 : (brushKind == BrushKind.crayon ? 6 : 8);
    final spread = brushKind == BrushKind.pencil ? size * 0.28 : size * 0.45;
    final dotRadius = brushKind == BrushKind.pencil
        ? max(0.7, size * 0.22)
        : (brushKind == BrushKind.crayon ? max(1.2, size * 0.18) : max(1.0, size * 0.15));

    final baseAlpha = brushKind == BrushKind.pencil
        ? (color.a * 0.65).clamp(0.15, 0.9)
        : (brushKind == BrushKind.crayon ? (color.a * 0.55).clamp(0.15, 0.85) : (color.a * 0.35).clamp(0.1, 0.65));

    if (points.length > 1) {
      canvas.drawPath(
        _smoothPolylinePath(points),
        Paint()
          ..color = color.withValues(alpha: baseAlpha * 0.5)
          ..strokeWidth = brushKind == BrushKind.pencil ? max(1.0, size * 0.6) : size * 0.75
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
    }

    final grainPaint = Paint()
      ..color = color.withValues(alpha: baseAlpha)
      ..style = PaintingStyle.fill;

    for (int i = 0; i < points.length; i++) {
      final pt = points[i];
      for (int g = 0; g < grainCount; g++) {
        final ox = (rand.nextDouble() - 0.5) * 2 * spread;
        final oy = (rand.nextDouble() - 0.5) * 2 * spread;
        canvas.drawCircle(Offset(pt.x + ox, pt.y + oy), dotRadius, grainPaint);
      }
      if (i + 1 < points.length) {
        final next = points[i + 1];
        final midX = (pt.x + next.x) / 2;
        final midY = (pt.y + next.y) / 2;
        for (int g = 0; g < grainCount; g++) {
          final ox = (rand.nextDouble() - 0.5) * 2 * spread;
          final oy = (rand.nextDouble() - 0.5) * 2 * spread;
          canvas.drawCircle(Offset(midX + ox, midY + oy), dotRadius, grainPaint);
        }
      }
    }
    return;
  }

  if (brushKind == BrushKind.calligraphy) {
    if (points.length == 1) {
      canvas.save();
      canvas.translate(start.dx, start.dy);
      canvas.rotate(-pi / 5);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: size * 1.4, height: max(2.0, size * 0.35)),
        Paint()..color = color,
      );
      canvas.restore();
      return;
    }
    final nibHalf = size * 0.65;
    final cosA = cos(-pi / 5);
    final sinA = sin(-pi / 5);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    for (int i = 0; i < points.length - 1; i++) {
      final a = points[i];
      final b = points[i + 1];
      final dx = nibHalf * cosA;
      final dy = nibHalf * sinA;
      final quad = Path()
        ..moveTo(a.x - dx, a.y - dy)
        ..lineTo(a.x + dx, a.y + dy)
        ..lineTo(b.x + dx, b.y + dy)
        ..lineTo(b.x - dx, b.y - dy)
        ..close();
      canvas.drawPath(quad, paint);
    }
    return;
  }

  if (brushKind == BrushKind.ballpoint || brushKind == BrushKind.marker) {
    final strokePaint = Paint()
      ..color = color
      ..strokeWidth = size
      ..strokeCap = brushKind == BrushKind.marker ? StrokeCap.square : StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    if (points.length == 1) {
      canvas.drawCircle(start, size / 2, strokePaint..style = PaintingStyle.fill);
      return;
    }
    canvas.drawPath(_smoothPolylinePath(points), strokePaint);
    return;
  }

  // Fountain pen & Highlighter via perfect_freehand
  if (points.length == 1) {
    canvas.drawCircle(start, size / 2, Paint()..color = color);
    return;
  }

  final StrokeOptions options = brushKind == BrushKind.highlighter
      ? StrokeOptions(
          size: size,
          thinning: -0.1,
          smoothing: 0.5,
          streamline: 0.5,
          simulatePressure: false,
        )
      : StrokeOptions(
          size: size,
          thinning: 0.6,
          smoothing: 0.8,
          streamline: 0.7,
          simulatePressure: true,
        );

  final outlinePoints = getStroke(points, options: options);
  if (outlinePoints.isEmpty) return;

  final path = Path()..moveTo(outlinePoints.first.dx, outlinePoints.first.dy);
  for (var i = 1; i < outlinePoints.length; i++) {
    path.lineTo(outlinePoints[i].dx, outlinePoints[i].dy);
  }
  path.close();
  canvas.drawPath(
    path,
    Paint()
      ..color = color
      ..style = PaintingStyle.fill,
  );
}

Path _smoothPolylinePath(List<PointVector> points) {
  final path = Path()..moveTo(points.first.x, points.first.y);
  if (points.length == 2) {
    path.lineTo(points[1].x, points[1].y);
    return path;
  }
  for (int i = 1; i < points.length - 1; i++) {
    final p0 = points[i];
    final p1 = points[i + 1];
    path.quadraticBezierTo(p0.x, p0.y, (p0.x + p1.x) / 2, (p0.y + p1.y) / 2);
  }
  path.lineTo(points.last.x, points.last.y);
  return path;
}
