import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfx/pdfx.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:math';

import '../../../core/ai/ai_gateway_models.dart';
import '../../../core/ai/study_ai_gateway.dart';
import '../../../core/api/ai_gateway_service.dart';
import '../../../core/pdf/local_pdf_export_service.dart';
import '../../../core/rag/rag_mode_bar.dart';
import '../../../core/rag/rag_models.dart';
import '../application/annotation_provider.dart';
import '../../../core/database/annotation_repository.dart';
import '../../../shared/drawing/color_mixer_sheet.dart';
import '../../../shared/drawing/study_brush.dart';
import '../../../shared/widgets/study_ui.dart';

enum DrawingTool { pen, highlighter, eraser, sticky_note, bookmark, rectangle, circle, line, arrow, triangle, star }

class Stroke {
  final List<PointVector> points;
  final Color color;
  final double size;
  final DrawingTool tool;
  final BrushKind brushKind;
  final bool isFilled;

  Stroke({
    required this.points,
    required this.color,
    required this.size,
    required this.tool,
    BrushKind? brushKind,
    this.isFilled = false,
  }) : brushKind = brushKind ??
            (tool == DrawingTool.highlighter
                ? BrushKind.highlighter
                : (tool == DrawingTool.eraser ? BrushKind.eraser : BrushKind.fountainPen));

  String toJsonStr() {
    return jsonEncode({
      'points': points.map((p) => {'x': p.x, 'y': p.y}).toList(),
      'color': color.toARGB32(),
      'size': size,
      'tool': tool.index,
      'brush': brushKind.name,
      'filled': isFilled,
    });
  }

  static Stroke fromJsonStr(String jsonStr) {
    final map = jsonDecode(jsonStr);
    final pointsList = map['points'] as List;
    final points = pointsList
        .map((p) => PointVector((p['x'] as num).toDouble(), (p['y'] as num).toDouble()))
        .toList();
    final toolIndex = (map['tool'] as num).toInt().clamp(0, DrawingTool.values.length - 1);
    final tool = DrawingTool.values[toolIndex];
    final parsedBrush = brushKindFromName(map['brush'] as String?);
    return Stroke(
      points: points,
      color: Color((map['color'] as num).toInt()),
      size: (map['size'] as num).toDouble(),
      tool: tool,
      brushKind: parsedBrush,
      isFilled: map['filled'] == true,
    );
  }
}

class SeriousStudyScreen extends ConsumerStatefulWidget {
  final String? filePath;
  final String? documentId;
  
  const SeriousStudyScreen({super.key, this.filePath, this.documentId});

  @override
  ConsumerState<SeriousStudyScreen> createState() => _SeriousStudyScreenState();
}

class _SeriousStudyScreenState extends ConsumerState<SeriousStudyScreen> {
  PdfController? _pdfController;
  bool _missingFile = false;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  
  final AiGatewayService _aiService = AiGatewayService();
  final TextEditingController _chatController = TextEditingController();
  final List<Map<String, String>> _messages = [];
  bool _isTyping = false;
  RagAnswerMode _ragMode = RagAnswerMode.myMaterials;
  
  late String _currentDocumentId; 
  
  // Voice AI
  late AudioRecorder _audioRecorder;
  late AudioPlayer _audioPlayer;
  bool _isRecording = false;

  // Scribble Mode
  bool _isDrawingMode = false;
  bool _showBrushSettings = false;
  DrawingTool _currentTool = DrawingTool.pen;
  BrushKind _currentBrushKind = BrushKind.fountainPen;
  bool _fillShape = false;
  Stroke? _currentStroke;
  Color _currentColor = Colors.black;
  double _currentSize = 4.0;
  double _currentOpacity = 1.0;
  final List<Color> _customSwatches = [];

  int _currentPage = 1;

  @override
  void initState() {
    super.initState();
    _currentDocumentId = widget.documentId ?? "test_document_id";
    
    _audioRecorder = AudioRecorder();
    _audioPlayer = AudioPlayer();

    if (widget.filePath != null && !File(widget.filePath!).existsSync()) {
      _missingFile = true;
    } else {
      _pdfController = PdfController(
        document: widget.filePath != null
            ? PdfDocument.openFile(widget.filePath!)
            : PdfDocument.openAsset('assets/sample.pdf'),
      );
    }
  }

  @override
  void dispose() {
    _pdfController?.dispose();
    _chatController.dispose();
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  // --- Annotations & Gestures --- //

  void _onPanStart(DragStartDetails details, int page) {
    if (!_isDrawingMode) return;
    
    if (_currentTool == DrawingTool.sticky_note || _currentTool == DrawingTool.bookmark) return;

    setState(() {
      _showBrushSettings = false; // Hide settings when drawing starts
      final effectiveBrush = _currentTool == DrawingTool.eraser
          ? BrushKind.eraser
          : (_currentTool == DrawingTool.highlighter
              ? BrushKind.highlighter
              : _currentBrushKind);
      final alpha = _currentTool == DrawingTool.highlighter
          ? min(_currentOpacity, 0.45)
          : _currentOpacity;
      _currentStroke = Stroke(
        points: [PointVector(details.localPosition.dx, details.localPosition.dy)],
        color: _currentColor.withValues(alpha: alpha),
        size: _currentSize,
        tool: _currentTool,
        brushKind: effectiveBrush,
        isFilled: _fillShape,
      );
    });
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (!_isDrawingMode || _currentStroke == null) return;
    setState(() {
      if (_currentStroke!.tool == DrawingTool.pen || _currentStroke!.tool == DrawingTool.highlighter || _currentStroke!.tool == DrawingTool.eraser) {
        _currentStroke!.points.add(PointVector(details.localPosition.dx, details.localPosition.dy));
      } else {
        if (_currentStroke!.points.length > 1) {
          _currentStroke!.points.removeLast();
        }
        _currentStroke!.points.add(PointVector(details.localPosition.dx, details.localPosition.dy));
      }
    });
  }

  void _onPanEnd(DragEndDetails details, int page) {
    if (!_isDrawingMode || _currentStroke == null) return;
    
    final finalStroke = _currentStroke!;
    setState(() {
      _currentStroke = null;
    });

    if (finalStroke.points.length > 1 || finalStroke.tool == DrawingTool.pen || finalStroke.tool == DrawingTool.highlighter || finalStroke.tool == DrawingTool.eraser) {
      ref.read(annotationNotifierProvider(_currentDocumentId).notifier).addAnnotation(
        page: page,
        type: finalStroke.tool == DrawingTool.highlighter ? 'highlighter' : 'pen',
        geometry: finalStroke.toJsonStr(),
      );
    }
  }

  void _onTapUp(TapUpDetails details, int page) {
    if (!_isDrawingMode) return;

    if (_currentTool == DrawingTool.sticky_note) {
      _showStickyNoteDialog(page, details.localPosition);
    } else if (_currentTool == DrawingTool.bookmark) {
      final pos = {'x': details.localPosition.dx, 'y': details.localPosition.dy};
      ref.read(annotationNotifierProvider(_currentDocumentId).notifier).addAnnotation(
        page: page,
        type: 'bookmark',
        geometry: jsonEncode(pos),
      );
    }
  }

  Future<void> _showStickyNoteDialog(int page, Offset position) async {
    final textController = TextEditingController();
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add Sticky Note'),
        content: TextField(
          controller: textController,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'Type your note here...'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, textController.text),
            child: const Text('Save'),
          ),
        ],
      ),
    ).then((value) {
      if (value != null && (value as String).isNotEmpty) {
        final pos = {'x': position.dx, 'y': position.dy};
        ref.read(annotationNotifierProvider(_currentDocumentId).notifier).addAnnotation(
          page: page,
          type: 'sticky_note',
          geometry: jsonEncode(pos),
          content: value,
        );
      }
    });
  }

  // --- Voice / AI Handlers --- //
  Future<void> _sendMessage({
    bool grantCloudConsentOnce = false,
    String? retryQuery,
    AiTaskType? explicitTaskType,
  }) async {
    final query = retryQuery ?? _chatController.text.trim();
    if (query.isEmpty) return;

    setState(() {
      if (retryQuery == null) {
        _messages.add({'sender': 'user', 'text': query});
      }
      _isTyping = true;
    });
    if (retryQuery == null) {
      _chatController.clear();
    }

    String response;
    try {
      final gateway = await ref.read(studyAiGatewayProvider.future);
      final config = ref.read(aiGatewayConfigProvider);
      final taskType = explicitTaskType ??
          (_ragMode == RagAnswerMode.research ? AiTaskType.research : AiTaskType.qa);
      final aiResp = await gateway.executeStudyRequest(
        query: query,
        config: config,
        ragMode: _ragMode,
        complexity: _ragMode == RagAnswerMode.research
            ? TaskComplexity.high
            : TaskComplexity.low,
        taskType: taskType,
        documentId: _currentDocumentId,
        overrideCloudConsentOnce: grantCloudConsentOnce,
      );
      ref.invalidate(aiUsageSummaryProvider);
      response = aiResp.text;
    } catch (e) {
      response = 'Offline study gateway fallback error: $e';
    }

    if (mounted) {
      setState(() {
        _messages.add({'sender': 'ai', 'text': response});
        _isTyping = false;
      });
    }
  }

  Future<void> _startRecording() async {
    try {
      if (await _audioRecorder.hasPermission()) {
        final tempDir = await getTemporaryDirectory();
        final path = '${tempDir.path}/voice_query.m4a';
        await _audioRecorder.start(
          const RecordConfig(encoder: AudioEncoder.aacLc),
          path: path,
        );
        setState(() => _isRecording = true);
      }
    } catch (e) {
      debugPrint('Error starting record: $e');
    }
  }

  Future<void> _stopRecordingAndSend() async {
    try {
      final path = await _audioRecorder.stop();
      setState(() => _isRecording = false);
      
      if (path != null) {
        setState(() => _isTyping = true);
        
        final result = await _aiService.sendVoiceChat(_currentDocumentId, path);
        
        if (mounted) {
          setState(() {
            _isTyping = false;
            if (result != null) {
              _messages.add({'sender': 'user', 'text': result['transcript']!});
              _messages.add({'sender': 'ai', 'text': '🎤 (Voice Message Played)'});
              _audioPlayer.play(DeviceFileSource(result['audioPath']!));
            } else {
              _messages.add({'sender': 'ai', 'text': 'Error processing voice chat.'});
            }
          });
        }
      }
    } catch (e) {
      debugPrint('Error stopping record: $e');
      setState(() => _isRecording = false);
    }
  }

  Future<void> _processAnnotations() async {
    if (widget.filePath == null) return;
    
    // Show loading
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Burning PDF Annotations Locally...')),
    );

    // Get all annotations
    final allAnnsAsync = ref.read(annotationNotifierProvider(_currentDocumentId));
    if (allAnnsAsync is! AsyncData) return;
    
    final annotations = allAnnsAsync.value!;
    
    // Prepare List of Maps for annotations and page metrics
    final List<Map<String, dynamic>> annList = [];
    for (var ann in annotations) {
      if (ann.geometry != null) {
        annList.add({
          'page': ann.page,
          'type': ann.type,
          'geometry': ann.geometry,
        });
      }
    }
    
    // For simplicity we will assume standard A4 size or a generic 800x1200 for the frontend canvas
    final Map<String, dynamic> metrics = {};
    for (int i = 1; i <= 300; i++) {
      metrics[i.toString()] = {'width': 800, 'height': 1200}; // Fallback for flutter canvas mapping
    }

    final localPdfService = LocalPdfExportService();
    final success = await localPdfService.burnAnnotationsToPdf(
      pdfPath: widget.filePath!,
      annotations: annList,
      pageMetrics: metrics,
    );

    if (!mounted) return;
    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Exported annotated PDF safely to LearningOS_Data/Exports!')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to burn annotations.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final annotationsAsync = ref.watch(annotationNotifierProvider(_currentDocumentId));

    return Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        title: const Text('Serious Study Workspace'),
        actions: [
          IconButton(
            icon: const Icon(Icons.save_alt),
            tooltip: 'Process / Burn to PDF',
            onPressed: _processAnnotations,
          ),
          IconButton(
            icon: const Icon(Icons.psychology),
            tooltip: 'AI Companion',
            onPressed: () {
              _scaffoldKey.currentState?.openEndDrawer();
            },
          ),
          IconButton(
            icon: Icon(
              _isRecording ? Icons.stop_circle_rounded : Icons.mic,
              color: _isRecording ? Colors.redAccent : null,
            ),
            tooltip: _isRecording ? 'Stop & Send Voice Note' : 'Record Voice Note',
            onPressed: _isRecording ? _stopRecordingAndSend : _startRecording,
          ),
        ],
      ),
      body: _missingFile || _pdfController == null
          ? StudyErrorState(
              title: 'Document File Unavailable',
              message:
                  'This study document could not be loaded from disk (${widget.filePath ?? "unknown path"}).',
              actionLabel: 'Back to Library',
              onRetry: () => Navigator.of(context).maybePop(),
            )
          : Stack(
        children: [
          PdfView(
            controller: _pdfController!,
            scrollDirection: Axis.vertical,
            onPageChanged: (page) {
              setState(() => _currentPage = page);
            },
            physics: _isDrawingMode ? const NeverScrollableScrollPhysics() : null,
            builders: PdfViewBuilders<DefaultBuilderOptions>(
              options: const DefaultBuilderOptions(),
              errorBuilder: (context, error) => StudyErrorState(
                title: 'Unable to Render PDF',
                message: 'Failed to open PDF document: $error',
                actionLabel: 'Back to Library',
                onRetry: () => Navigator.of(context).maybePop(),
              ),
              pageBuilder: (context, Future<PdfPageImage> pageImage, int index, PdfDocument document) {
                final pageNumber = index + 1;
                return PhotoViewGalleryPageOptions.customChild(
                  disableGestures: _isDrawingMode,
                  child: FutureBuilder<PdfPageImage>(
                    future: pageImage,
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                      
                      final image = snapshot.data!;
                      
                      List<StudyAnnotation> pageAnnotations = [];
                      if (annotationsAsync is AsyncData) {
                        pageAnnotations = annotationsAsync.value!.where((a) => a.page == pageNumber).toList();
                      }

                      final strokes = pageAnnotations
                          .where((a) => a.type == 'pen' || a.type == 'highlighter')
                          .map((a) => Stroke.fromJsonStr(a.geometry!))
                          .toList();

                      return Stack(
                        children: [
                          Positioned.fill(
                            child: Image.memory(
                              image.bytes,
                              fit: BoxFit.contain,
                            ),
                          ),
                          // Saved Strokes
                          Positioned.fill(
                            child: CustomPaint(
                              painter: ScribblePainter(strokes, _currentPage == pageNumber ? _currentStroke : null),
                            ),
                          ),
                          // Sticky Notes & Bookmarks
                          for (final ann in pageAnnotations.where((a) => a.type == 'sticky_note' || a.type == 'bookmark'))
                            _buildAnnotationOverlay(ann),
                          
                          // Input Layer
                          if (_isDrawingMode)
                            Positioned.fill(
                              child: GestureDetector(
                                onPanStart: (d) => _onPanStart(d, pageNumber),
                                onPanUpdate: _onPanUpdate,
                                onPanEnd: (d) => _onPanEnd(d, pageNumber),
                                onTapUp: (d) => _onTapUp(d, pageNumber),
                                behavior: HitTestBehavior.translucent,
                                child: Container(color: Colors.transparent),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                );
              },
            ),
          ),
          
          if (_isDrawingMode)
            Positioned(
              bottom: 24,
              left: 0,
              right: 0,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_showBrushSettings) _buildBrushSettingsPanel(),
                    if (_showBrushSettings) const SizedBox(height: 12),
                    _buildGlassmorphicDock(),
                  ],
                ),
              ),
            ),
        ],
      ),
      endDrawer: Drawer(
        width: 350,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16.0),
              color: Theme.of(context).colorScheme.primaryContainer,
              width: double.infinity,
              child: const SafeArea(
                child: Text(
                  'AI Companion',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            RagModeBar(
              selectedMode: _ragMode,
              onModeChanged: (mode) => setState(() => _ragMode = mode),
              aiMode: ref.watch(aiGatewayConfigProvider).mode,
              onAiModeChanged: (nextMode) {
                ref.read(aiGatewayConfigProvider.notifier).update(
                      (state) => state.copyWith(mode: nextMode),
                    );
              },
            ),
            TutorQuickPromptsBar(
              onPromptSelected: (prompt, taskType) =>
                  _sendMessage(retryQuery: prompt, explicitTaskType: taskType),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  final msg = _messages[index];
                  final isUser = msg['sender'] == 'user';
                  return Align(
                    alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isUser 
                            ? Theme.of(context).colorScheme.primary 
                            : Theme.of(context).colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        msg['text']!,
                        style: TextStyle(
                          color: isUser 
                              ? Theme.of(context).colorScheme.onPrimary 
                              : Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (_isTyping)
              const Padding(
                padding: EdgeInsets.all(8.0),
                child: CircularProgressIndicator(),
              ),
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _chatController,
                      decoration: const InputDecoration(
                        hintText: 'Ask about this document...',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  GestureDetector(
                    onLongPressStart: (_) => _startRecording(),
                    onLongPressEnd: (_) => _stopRecordingAndSend(),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _isRecording ? Colors.red : Theme.of(context).colorScheme.primaryContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _isRecording ? Icons.mic : Icons.mic_none,
                        color: _isRecording ? Colors.white : Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.send),
                    onPressed: _sendMessage,
                  ),
                ],
              ),
            )
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          setState(() {
            _isDrawingMode = !_isDrawingMode;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(_isDrawingMode ? 'Drawing Mode Enabled' : 'Drawing Mode Disabled (Scroll to pan)'),
              duration: const Duration(seconds: 2),
            ),
          );
        },
        tooltip: 'Toggle Drawing Mode',
        backgroundColor: _isDrawingMode ? Colors.redAccent : Theme.of(context).colorScheme.primaryContainer,
        child: Icon(_isDrawingMode ? Icons.edit_off : Icons.edit),
      ),
    );
  }

  Widget _buildGlassmorphicDock() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 15, sigmaY: 15),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface.withOpacity(0.6),
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: Colors.white.withOpacity(0.2), width: 1.5),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 20, spreadRadius: -5),
            ],
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.undo, size: 22),
                  tooltip: 'Undo',
                  onPressed: () => ref.read(annotationNotifierProvider(_currentDocumentId).notifier).undo(),
                ),
                IconButton(
                  icon: const Icon(Icons.redo, size: 22),
                  tooltip: 'Redo',
                  onPressed: () => ref.read(annotationNotifierProvider(_currentDocumentId).notifier).redo(),
                ),
                Container(width: 1, height: 24, color: Colors.grey.withOpacity(0.5), margin: const EdgeInsets.symmetric(horizontal: 4)),
                _buildToolButton(DrawingTool.pen, Icons.edit),
                _buildToolButton(DrawingTool.highlighter, Icons.brush),
                _buildToolButton(DrawingTool.eraser, Icons.phonelink_erase),
                IconButton(
                  icon: Icon(Icons.tune, color: _showBrushSettings ? Theme.of(context).colorScheme.primary : Colors.grey),
                  tooltip: 'Brush Settings',
                  onPressed: () => setState(() => _showBrushSettings = !_showBrushSettings),
                ),
                Container(width: 1, height: 24, color: Colors.grey.withOpacity(0.5), margin: const EdgeInsets.symmetric(horizontal: 4)),
                _buildToolButton(DrawingTool.sticky_note, Icons.sticky_note_2),
                _buildToolButton(DrawingTool.rectangle, Icons.crop_square),
                _buildToolButton(DrawingTool.circle, Icons.circle_outlined),
                _buildToolButton(DrawingTool.triangle, Icons.change_history),
                _buildToolButton(DrawingTool.star, Icons.star_border),
                _buildToolButton(DrawingTool.line, Icons.horizontal_rule),
                _buildToolButton(DrawingTool.arrow, Icons.arrow_outward),
                Container(width: 1, height: 24, color: Colors.grey.withOpacity(0.5), margin: const EdgeInsets.symmetric(horizontal: 4)),
                for (final color in _customSwatches.take(4)) _buildColorButton(color),
                _buildColorButton(Colors.black),
                _buildColorButton(Colors.redAccent),
                _buildColorButton(Colors.orangeAccent),
                _buildColorButton(Colors.blueAccent),
                _buildColorButton(Colors.greenAccent),
                _buildColorButton(Colors.purpleAccent),
                _buildColorButton(Colors.yellow),
                _buildColorButton(Colors.white),
                IconButton(
                  icon: const Icon(Icons.palette_outlined, size: 22),
                  tooltip: 'More Colors & Color Mixer',
                  onPressed: _openColorMixer,
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
        if (_currentTool == DrawingTool.eraser) {
          _currentTool = DrawingTool.pen;
        }
      });
    }
  }

  Widget _buildBrushSettingsPanel() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 15, sigmaY: 15),
        child: Container(
          width: 360,
          constraints: const BoxConstraints(maxHeight: 300),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface.withOpacity(0.82),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withOpacity(0.2)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Brushes & Coloring Tools', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: kBrushCatalog.map((meta) {
                    final isSelected = (_currentTool == DrawingTool.eraser && meta.kind == BrushKind.eraser) ||
                        (_currentTool == DrawingTool.highlighter && meta.kind == BrushKind.highlighter) ||
                        (_currentTool == DrawingTool.pen && _currentBrushKind == meta.kind);
                    return ChoiceChip(
                      avatar: Icon(meta.icon, size: 14),
                      label: Text(meta.label, style: const TextStyle(fontSize: 11)),
                      selected: isSelected,
                      onSelected: (_) => setState(() {
                        if (meta.kind == BrushKind.eraser) {
                          _currentTool = DrawingTool.eraser;
                        } else if (meta.kind == BrushKind.highlighter) {
                          _currentTool = DrawingTool.highlighter;
                        } else {
                          _currentTool = DrawingTool.pen;
                          _currentBrushKind = meta.kind;
                        }
                        _currentSize = meta.defaultSize;
                        _currentOpacity = meta.defaultOpacity;
                      }),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.line_weight, size: 18),
                    const SizedBox(width: 8),
                    Text('Size (${_currentSize.round()})', style: const TextStyle(fontSize: 12)),
                    Expanded(
                      child: Slider(
                        value: _currentSize.clamp(1.0, 50.0),
                        min: 1.0,
                        max: 50.0,
                        divisions: 49,
                        label: _currentSize.round().toString(),
                        onChanged: (val) => setState(() => _currentSize = val),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Icon(Icons.opacity, size: 18),
                    const SizedBox(width: 8),
                    Text('Opacity (${(_currentOpacity * 100).round()}%)', style: const TextStyle(fontSize: 12)),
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
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    FilterChip(
                      label: const Text('Fill Shapes', style: TextStyle(fontSize: 11)),
                      selected: _fillShape,
                      onSelected: (val) => setState(() => _fillShape = val),
                    ),
                    TextButton.icon(
                      onPressed: _openColorMixer,
                      icon: const Icon(Icons.colorize, size: 16),
                      label: const Text('Color Mixer'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAnnotationOverlay(StudyAnnotation ann) {
    if (ann.geometry == null) return const SizedBox();
    final posMap = jsonDecode(ann.geometry!);
    final dx = posMap['x'] as double;
    final dy = posMap['y'] as double;

    return Positioned(
      left: dx - 16,
      top: dy - 16,
      child: GestureDetector(
        onTap: () {
          if (ann.type == 'sticky_note') {
            showDialog(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Sticky Note'),
                content: Text(ann.content ?? ''),
                actions: [
                  TextButton(
                    onPressed: () {
                      ref.read(annotationNotifierProvider(_currentDocumentId).notifier).deleteAnnotation(ann.id);
                      Navigator.pop(context);
                    },
                    child: const Text('Delete', style: TextStyle(color: Colors.red)),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            );
          }
        },
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: ann.type == 'sticky_note' ? Colors.yellow : Colors.redAccent,
            shape: BoxShape.circle,
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
          ),
          child: Icon(
            ann.type == 'sticky_note' ? Icons.sticky_note_2 : Icons.bookmark,
            size: 16,
            color: Colors.black87,
          ),
        ),
      ),
    );
  }

  Widget _buildColorButton(Color color) {
    final isSelected = _currentColor.value == color.value;
    return GestureDetector(
      onTap: () => setState(() => _currentColor = color),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.symmetric(horizontal: 6),
        width: isSelected ? 28 : 24,
        height: isSelected ? 28 : 24,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: isSelected ? Theme.of(context).colorScheme.primary : Colors.grey.withOpacity(0.3),
            width: isSelected ? 3 : 1,
          ),
          boxShadow: isSelected ? [BoxShadow(color: color.withOpacity(0.4), blurRadius: 8)] : [],
        ),
      ),
    );
  }

  Widget _buildToolButton(DrawingTool tool, IconData icon) {
    final isSelected = _currentTool == tool;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: isSelected ? Theme.of(context).colorScheme.primary.withOpacity(0.2) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: IconButton(
        icon: Icon(icon, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.grey, size: 22),
        onPressed: () => setState(() {
          _currentTool = tool;
          if (tool == DrawingTool.highlighter) {
            _currentSize = 15.0; // Default thicker for highlighter
          }
        }),
      ),
    );
  }
}

class ScribblePainter extends CustomPainter {
  final List<Stroke> strokes;
  final Stroke? currentStroke;

  ScribblePainter(this.strokes, this.currentStroke);

  @override
  void paint(Canvas canvas, Size size) {
    final allStrokes = List<Stroke>.from(strokes);
    if (currentStroke != null) {
      allStrokes.add(currentStroke!);
    }

    canvas.saveLayer(Offset.zero & size, Paint());
    for (var stroke in allStrokes) {
      if (stroke.points.isEmpty) continue;

      if (stroke.tool == DrawingTool.pen || stroke.tool == DrawingTool.eraser || stroke.tool == DrawingTool.highlighter) {
        paintFreehandBrushStroke(
          canvas: canvas,
          points: stroke.points,
          color: stroke.color,
          size: stroke.size,
          brushKind: stroke.brushKind,
        );
        continue;
      }

      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = stroke.size
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = stroke.isFilled ? PaintingStyle.fill : PaintingStyle.stroke;

      final start = Offset(stroke.points.first.x, stroke.points.first.y);
      final end = Offset(stroke.points.last.x, stroke.points.last.y);

      if (stroke.tool == DrawingTool.rectangle) {
        canvas.drawRect(Rect.fromPoints(start, end), paint);
      } else if (stroke.tool == DrawingTool.circle) {
        final radius = (start - end).distance / 2;
        final center = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
        canvas.drawCircle(center, radius, paint);
      } else if (stroke.tool == DrawingTool.line) {
        canvas.drawLine(start, end, paint..style = PaintingStyle.stroke);
      } else if (stroke.tool == DrawingTool.arrow) {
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
      } else if (stroke.tool == DrawingTool.triangle) {
        final path = Path()
          ..moveTo((start.dx + end.dx) / 2, start.dy)
          ..lineTo(end.dx, end.dy)
          ..lineTo(start.dx, end.dy)
          ..close();
        canvas.drawPath(path, paint);
      } else if (stroke.tool == DrawingTool.star) {
        final radius = (start - end).distance / 2;
        final center = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
        final path = Path();
        for (int i = 0; i < 10; i++) {
          final angle = -pi / 2 + (i * pi / 5);
          final r = i.isEven ? radius : radius / 2;
          final p = Offset(center.dx + r * cos(angle), center.dy + r * sin(angle));
          if (i == 0) {
            path.moveTo(p.dx, p.dy);
          } else {
            path.lineTo(p.dx, p.dy);
          }
        }
        path.close();
        canvas.drawPath(path, paint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant ScribblePainter oldDelegate) => true;
}
