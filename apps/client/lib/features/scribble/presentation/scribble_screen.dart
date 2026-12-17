import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:perfect_freehand/perfect_freehand.dart';

import '../../../core/filesystem/filesystem_service.dart';
import '../../../shared/drawing/color_mixer_sheet.dart';
import '../../../shared/drawing/study_brush.dart';

enum ScribbleShapeMode { freehand, rectangle, circle, line, arrow, triangle, star }

enum CanvasPaperMode { dark, whitePaper, creamPaper, ruled, grid, dotted }

class Stroke {
  final List<PointVector> points;
  final Color color;
  final double size;
  final BrushKind brushKind;
  final ScribbleShapeMode shapeMode;
  final bool isFilled;

  bool get isEraser => brushKind == BrushKind.eraser;

  Stroke({
    required this.points,
    required this.color,
    required this.size,
    this.brushKind = BrushKind.fountainPen,
    this.shapeMode = ScribbleShapeMode.freehand,
    this.isFilled = false,
  });
}

class ScribbleScreen extends StatefulWidget {
  const ScribbleScreen({super.key});

  @override
  State<ScribbleScreen> createState() => _ScribbleScreenState();
}

class _ScribbleScreenState extends State<ScribbleScreen> {
  final List<Stroke> strokes = [];
  final List<Stroke> _redoStack = [];
  Stroke? currentStroke;

  Color _currentColor = const Color(0xFFFFFFFF);
  double _currentSize = 5.0;
  double _currentOpacity = 1.0;
  BrushKind _brushKind = BrushKind.fountainPen;
  ScribbleShapeMode _shapeMode = ScribbleShapeMode.freehand;
  bool _fillShape = false;
  bool _showBrushPanel = false;
  CanvasPaperMode _paperMode = CanvasPaperMode.dark;

  final List<Color> _customSwatches = [];
  final List<Color> _quickColors = [
    const Color(0xFFFFFFFF),
    const Color(0xFF111111),
    const Color(0xFFEF4444),
    const Color(0xFFF97316),
    const Color(0xFFEAB308),
    const Color(0xFF22C55E),
    const Color(0xFF06B6D4),
    const Color(0xFF3B82F6),
    const Color(0xFF8B5CF6),
    const Color(0xFFEC4899),
  ];

  final GlobalKey _canvasKey = GlobalKey();

  void _onPointerDown(PointerDownEvent event) {
    final effectiveColor = _currentColor.withValues(alpha: _currentOpacity);
    setState(() {
      _showBrushPanel = false;
      currentStroke = Stroke(
        points: [PointVector(event.localPosition.dx, event.localPosition.dy)],
        color: effectiveColor,
        size: _currentSize,
        brushKind: _brushKind,
        shapeMode: _brushKind == BrushKind.eraser ? ScribbleShapeMode.freehand : _shapeMode,
        isFilled: _fillShape,
      );
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (currentStroke == null) return;
    setState(() {
      if (currentStroke!.shapeMode == ScribbleShapeMode.freehand) {
        currentStroke!.points.add(PointVector(event.localPosition.dx, event.localPosition.dy));
      } else {
        if (currentStroke!.points.length > 1) {
          currentStroke!.points.removeLast();
        }
        currentStroke!.points.add(PointVector(event.localPosition.dx, event.localPosition.dy));
      }
    });
  }

  void _onPointerUp(PointerUpEvent event) {
    if (currentStroke == null) return;
    setState(() {
      strokes.add(currentStroke!);
      _redoStack.clear();
      currentStroke = null;
    });
  }

  void _clearCanvas() {
    if (strokes.isEmpty) return;
    setState(() {
      strokes.clear();
      _redoStack.clear();
      currentStroke = null;
    });
  }

  void _undo() {
    if (strokes.isEmpty) return;
    setState(() {
      _redoStack.add(strokes.removeLast());
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    setState(() {
      strokes.add(_redoStack.removeLast());
    });
  }

  void _selectBrush(BrushKind kind) {
    final meta = brushMetaFor(kind);
    setState(() {
      _brushKind = kind;
      _currentSize = meta.defaultSize;
      _currentOpacity = meta.defaultOpacity;
      if (kind == BrushKind.eraser) {
        _shapeMode = ScribbleShapeMode.freehand;
      }
    });
  }

  Future<void> _openColorMixer() async {
    final picked = await showColorMixerDialog(
      context: context,
      initialColor: _currentColor.withValues(alpha: _currentOpacity),
      customSwatches: _customSwatches,
      onSaveCustomSwatch: (color) {
        final opaque = color.withValues(alpha: 1.0);
        if (!_customSwatches.any((c) => c.toARGB32() == opaque.toARGB32())) {
          setState(() => _customSwatches.insert(0, opaque));
        }
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _currentColor = picked.withValues(alpha: 1.0);
        _currentOpacity = picked.a.clamp(0.05, 1.0);
        if (_brushKind == BrushKind.eraser) {
          _brushKind = BrushKind.fountainPen;
        }
      });
    }
  }

  Future<void> _saveCanvas() async {
    if (kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PNG export requires Desktop or Mobile storage.')),
      );
      return;
    }
    try {
      final boundary = _canvasKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      final buffer = byteData.buffer.asUint8List();
      final dirPath = FilesystemService.scribblesTempPath ??
          (await getApplicationDocumentsDirectory()).path;
      final dir = Directory(dirPath);
      if (!await dir.exists()) await dir.create(recursive: true);

      final filename = 'Scribble_${DateTime.now().millisecondsSinceEpoch}.png';
      final file = File(p.join(dirPath, filename));
      await file.writeAsBytes(buffer);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved: ${file.path}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save image: $e')),
        );
      }
    }
  }

  Color _paperBackgroundColor(BuildContext context) {
    switch (_paperMode) {
      case CanvasPaperMode.dark:
        return Theme.of(context).colorScheme.surface;
      case CanvasPaperMode.whitePaper:
      case CanvasPaperMode.ruled:
      case CanvasPaperMode.grid:
      case CanvasPaperMode.dotted:
        return const Color(0xFFFAFAFA);
      case CanvasPaperMode.creamPaper:
        return const Color(0xFFFDF6E3);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeMeta = brushMetaFor(_brushKind);
    final allColors = [
      ..._customSwatches,
      ..._quickColors,
    ];

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Scribble Canvas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text(
              '${activeMeta.label}${_shapeMode != ScribbleShapeMode.freehand ? ' • ${_shapeMode.name}' : ''}',
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<CanvasPaperMode>(
            icon: const Icon(Icons.layers_outlined),
            tooltip: 'Canvas Paper Style',
            onSelected: (mode) => setState(() {
              _paperMode = mode;
              if (mode != CanvasPaperMode.dark && _currentColor == const Color(0xFFFFFFFF)) {
                _currentColor = const Color(0xFF111111);
              } else if (mode == CanvasPaperMode.dark && _currentColor == const Color(0xFF111111)) {
                _currentColor = const Color(0xFFFFFFFF);
              }
            }),
            itemBuilder: (_) => const [
              PopupMenuItem(value: CanvasPaperMode.dark, child: Text('Dark Studio')),
              PopupMenuItem(value: CanvasPaperMode.whitePaper, child: Text('White Paper')),
              PopupMenuItem(value: CanvasPaperMode.creamPaper, child: Text('Warm Cream Paper')),
              PopupMenuItem(value: CanvasPaperMode.ruled, child: Text('Ruled Notebook')),
              PopupMenuItem(value: CanvasPaperMode.grid, child: Text('Graph Grid')),
              PopupMenuItem(value: CanvasPaperMode.dotted, child: Text('Dotted Grid')),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.save),
            onPressed: _saveCanvas,
            tooltip: 'Save PNG',
          ),
          IconButton(
            icon: const Icon(Icons.undo),
            onPressed: strokes.isNotEmpty ? _undo : null,
            tooltip: 'Undo',
          ),
          IconButton(
            icon: const Icon(Icons.redo),
            onPressed: _redoStack.isNotEmpty ? _redo : null,
            tooltip: 'Redo',
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: strokes.isNotEmpty ? _clearCanvas : null,
            tooltip: 'Clear Canvas',
          ),
        ],
      ),
      body: Stack(
        children: [
          Listener(
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUp,
            child: RepaintBoundary(
              key: _canvasKey,
              child: Container(
                width: double.infinity,
                height: double.infinity,
                color: _paperBackgroundColor(context),
                child: CustomPaint(
                  painter: _PaperAndStrokesPainter(
                    paperMode: _paperMode,
                    strokes: strokes,
                    currentStroke: currentStroke,
                  ),
                ),
              ),
            ),
          ),
          if (_showBrushPanel)
            Positioned(
              left: 16,
              right: 16,
              bottom: 12,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Card(
                    elevation: 10,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Drawing & Coloring Brushes', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: kBrushCatalog.map((meta) {
                              final selected = _brushKind == meta.kind;
                              return ChoiceChip(
                                avatar: Icon(meta.icon, size: 16),
                                label: Text(meta.label, style: const TextStyle(fontSize: 12)),
                                selected: selected,
                                onSelected: (_) => _selectBrush(meta.kind),
                              );
                            }).toList(),
                          ),
                          const Divider(height: 18),
                          Row(
                            children: [
                              const Text('Shape:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: ScribbleShapeMode.values.map((mode) {
                                      final selected = _shapeMode == mode;
                                      return Padding(
                                        padding: const EdgeInsets.only(right: 6),
                                        child: ChoiceChip(
                                          label: Text(mode.name, style: const TextStyle(fontSize: 11)),
                                          selected: selected,
                                          onSelected: (_) => setState(() {
                                            _shapeMode = mode;
                                            if (_brushKind == BrushKind.eraser && mode != ScribbleShapeMode.freehand) {
                                              _brushKind = BrushKind.fountainPen;
                                            }
                                          }),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ),
                              ),
                              if (_shapeMode != ScribbleShapeMode.freehand &&
                                  _shapeMode != ScribbleShapeMode.line &&
                                  _shapeMode != ScribbleShapeMode.arrow)
                                FilterChip(
                                  label: const Text('Fill', style: TextStyle(fontSize: 11)),
                                  selected: _fillShape,
                                  onSelected: (v) => setState(() => _fillShape = v),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              const SizedBox(width: 58, child: Text('Size', style: TextStyle(fontSize: 12))),
                              Expanded(
                                child: Slider(
                                  value: _currentSize.clamp(1.0, 60.0),
                                  min: 1,
                                  max: 60,
                                  divisions: 59,
                                  label: _currentSize.round().toString(),
                                  onChanged: (val) => setState(() => _currentSize = val),
                                ),
                              ),
                              SizedBox(width: 34, child: Text('${_currentSize.round()}px', style: const TextStyle(fontSize: 11))),
                            ],
                          ),
                          Row(
                            children: [
                              const SizedBox(width: 58, child: Text('Opacity', style: TextStyle(fontSize: 12))),
                              Expanded(
                                child: Slider(
                                  value: _currentOpacity.clamp(0.05, 1.0),
                                  min: 0.05,
                                  max: 1.0,
                                  divisions: 19,
                                  label: '${(_currentOpacity * 100).round()}%',
                                  onChanged: (val) => setState(() => _currentOpacity = val),
                                ),
                              ),
                              SizedBox(width: 34, child: Text('${(_currentOpacity * 100).round()}%', style: const TextStyle(fontSize: 11))),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: BottomAppBar(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: () => setState(() => _showBrushPanel = !_showBrushPanel),
                icon: Icon(activeMeta.icon, size: 18),
                label: Text(activeMeta.label),
              ),
              const SizedBox(width: 6),
              IconButton(
                icon: Icon(
                  Icons.cleaning_services,
                  color: _brushKind == BrushKind.eraser
                      ? Theme.of(context).colorScheme.primary
                      : Colors.grey,
                ),
                onPressed: () => _selectBrush(BrushKind.eraser),
                tooltip: 'Eraser',
              ),
              const VerticalDivider(width: 14),
              FilledButton.tonalIcon(
                onPressed: _openColorMixer,
                icon: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: _currentColor.withValues(alpha: _currentOpacity),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white54),
                  ),
                ),
                label: const Text('Color Mixer'),
              ),
              const SizedBox(width: 6),
              for (final color in allColors)
                GestureDetector(
                  onTap: () => setState(() {
                    _currentColor = color;
                    if (_brushKind == BrushKind.eraser) {
                      _brushKind = BrushKind.fountainPen;
                    }
                  }),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: _currentColor.toARGB32() == color.toARGB32() ? 28 : 22,
                    height: _currentColor.toARGB32() == color.toARGB32() ? 28 : 22,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _currentColor.toARGB32() == color.toARGB32()
                            ? Theme.of(context).colorScheme.primary
                            : Colors.white30,
                        width: _currentColor.toARGB32() == color.toARGB32() ? 3 : 1,
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 10),
              SizedBox(
                width: 120,
                child: Slider(
                  value: _currentSize.clamp(1.0, 60.0),
                  min: 1,
                  max: 60,
                  onChanged: (val) => setState(() => _currentSize = val),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaperAndStrokesPainter extends CustomPainter {
  final CanvasPaperMode paperMode;
  final List<Stroke> strokes;
  final Stroke? currentStroke;

  _PaperAndStrokesPainter({
    required this.paperMode,
    required this.strokes,
    this.currentStroke,
  });

  @override
  void paint(Canvas canvas, Size size) {
    _paintPaperPattern(canvas, size);

    // Isolate strokes in a layer so BlendMode.clear erasers erase ink cleanly
    // without punching through the paper background.
    canvas.saveLayer(Offset.zero & size, Paint());
    for (final stroke in strokes) {
      _paintStroke(canvas, stroke);
    }
    if (currentStroke != null) {
      _paintStroke(canvas, currentStroke!);
    }
    canvas.restore();
  }

  void _paintPaperPattern(Canvas canvas, Size size) {
    if (paperMode == CanvasPaperMode.ruled) {
      final linePaint = Paint()
        ..color = const Color(0xFF93C5FD).withValues(alpha: 0.45)
        ..strokeWidth = 1;
      for (double y = 32; y < size.height; y += 32) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
      }
      final marginPaint = Paint()
        ..color = const Color(0xFFFCA5A5).withValues(alpha: 0.65)
        ..strokeWidth = 1.2;
      canvas.drawLine(const Offset(56, 0), Offset(56, size.height), marginPaint);
    } else if (paperMode == CanvasPaperMode.grid) {
      final gridPaint = Paint()
        ..color = const Color(0xFF94A3B8).withValues(alpha: 0.28)
        ..strokeWidth = 1;
      for (double x = 28; x < size.width; x += 28) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
      }
      for (double y = 28; y < size.height; y += 28) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
      }
    } else if (paperMode == CanvasPaperMode.dotted) {
      final dotPaint = Paint()
        ..color = const Color(0xFF64748B).withValues(alpha: 0.4)
        ..style = PaintingStyle.fill;
      for (double x = 24; x < size.width; x += 24) {
        for (double y = 24; y < size.height; y += 24) {
          canvas.drawCircle(Offset(x, y), 1.3, dotPaint);
        }
      }
    }
  }

  void _paintStroke(Canvas canvas, Stroke stroke) {
    if (stroke.points.isEmpty) return;

    if (stroke.shapeMode == ScribbleShapeMode.freehand) {
      paintFreehandBrushStroke(
        canvas: canvas,
        points: stroke.points,
        color: stroke.color,
        size: stroke.size,
        brushKind: stroke.brushKind,
      );
      return;
    }

    final start = Offset(stroke.points.first.x, stroke.points.first.y);
    final end = Offset(stroke.points.last.x, stroke.points.last.y);
    final paint = Paint()
      ..color = stroke.color
      ..strokeWidth = stroke.size
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = stroke.isFilled ? PaintingStyle.fill : PaintingStyle.stroke;

    switch (stroke.shapeMode) {
      case ScribbleShapeMode.rectangle:
        canvas.drawRect(Rect.fromPoints(start, end), paint);
        break;
      case ScribbleShapeMode.circle:
        final radius = (start - end).distance / 2;
        final center = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
        canvas.drawCircle(center, radius, paint);
        break;
      case ScribbleShapeMode.line:
        canvas.drawLine(start, end, paint..style = PaintingStyle.stroke);
        break;
      case ScribbleShapeMode.arrow:
        canvas.drawLine(start, end, paint..style = PaintingStyle.stroke);
        const arrowLength = 20.0;
        const arrowAngle = 0.5;
        final angle = (end - start).direction;
        final path = Path()
          ..moveTo(end.dx, end.dy)
          ..lineTo(end.dx - arrowLength * cos(angle - arrowAngle), end.dy - arrowLength * sin(angle - arrowAngle))
          ..moveTo(end.dx, end.dy)
          ..lineTo(end.dx - arrowLength * cos(angle + arrowAngle), end.dy - arrowLength * sin(angle + arrowAngle));
        canvas.drawPath(path, paint);
        break;
      case ScribbleShapeMode.triangle:
        final path = Path()
          ..moveTo((start.dx + end.dx) / 2, start.dy)
          ..lineTo(end.dx, end.dy)
          ..lineTo(start.dx, end.dy)
          ..close();
        canvas.drawPath(path, paint);
        break;
      case ScribbleShapeMode.star:
        final radius = (start - end).distance / 2;
        final center = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
        final path = Path();
        for (int i = 0; i < 10; i++) {
          final angle = -pi / 2 + (i * pi / 5);
          final r = i.isEven ? radius : radius / 2;
          final pt = Offset(center.dx + r * cos(angle), center.dy + r * sin(angle));
          if (i == 0) {
            path.moveTo(pt.dx, pt.dy);
          } else {
            path.lineTo(pt.dx, pt.dy);
          }
        }
        path.close();
        canvas.drawPath(path, paint);
        break;
      case ScribbleShapeMode.freehand:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _PaperAndStrokesPainter oldDelegate) => true;
}
