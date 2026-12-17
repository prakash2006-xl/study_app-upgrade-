import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database_provider.dart';
import '../metadata/metadata_repository.dart';
import '../rag/local_rag_engine.dart';
import '../rag/rag_models.dart';

enum ExamMarkScheme {
  marks2(2),
  marks5(5),
  marks10(10),
  marks16(16);

  final int marks;
  const ExamMarkScheme(this.marks);
}

class ExamAnswerResult {
  final String question;
  final ExamMarkScheme scheme;
  final String definition;
  final List<String> keyPoints;
  final List<String> formulas;
  final String diagramOutline;
  final String formattedAnswer;
  final List<VerifiedCitation> citations;
  final bool hasWarnings;
  final String? warning;

  const ExamAnswerResult({
    required this.question,
    required this.scheme,
    required this.definition,
    required this.keyPoints,
    required this.formulas,
    required this.diagramOutline,
    required this.formattedAnswer,
    required this.citations,
    this.hasWarnings = false,
    this.warning,
  });
}

/// Offline Exam Answer Engine producing structured 2, 5, 10, and 16-mark university
/// responses with preserved source terminology, formulas, flowcharts, and verified citations.
class ExamEngineService {
  final LocalRagEngine ragEngine;
  final MetadataRepository metadataRepository;

  ExamEngineService({
    required this.ragEngine,
    required this.metadataRepository,
  });

  Future<ExamAnswerResult> generateExamAnswer({
    required String question,
    ExamMarkScheme scheme = ExamMarkScheme.marks5,
    String? documentId,
    String? topicId,
  }) async {
    final tokenBudget = switch (scheme) {
      ExamMarkScheme.marks2 => 400,
      ExamMarkScheme.marks5 => 850,
      ExamMarkScheme.marks10 => 1400,
      ExamMarkScheme.marks16 => 1800,
    };

    final context = await ragEngine.retrieveContext(
      query: question,
      documentId: documentId,
      topicId: topicId,
      maxContextTokens: tokenBudget,
    );

    if (context.passages.isEmpty) {
      return ExamAnswerResult(
        question: question,
        scheme: scheme,
        definition: 'No verified passages matched "$question" in imported study materials.',
        keyPoints: const [],
        formulas: const [],
        diagramOutline: '',
        formattedAnswer:
            'Cannot draft a grounded ${scheme.marks}-mark answer: no matching passages were found in your imported study materials.',
        citations: const [],
        hasWarnings: true,
        warning: 'No source coverage found; import notes covering this topic or use authorized cloud escalation.',
      );
    }

    final sentences = <({String sentence, String citation, RetrievedPassage passage})>[];
    final formulas = <String>{};
    final headings = <String>[];

    for (final p in context.passages) {
      if (p.heading != null && p.heading!.trim().isNotEmpty && !headings.contains(p.heading!.trim())) {
        headings.add(p.heading!.trim());
      }
      final cite = '[${p.documentTitle}, p.${p.pageNumber}]';
      for (final rawLine in p.sanitizedContent.split('\n')) {
        final line = rawLine.trim();
        if (line.isEmpty) continue;
        if (RegExp(r'[=∑∫√±≤≥≈]|->|\^[0-9a-zA-Z]').hasMatch(line) && line.length <= 140) {
          formulas.add('$line $cite');
        }
      }

      final splitSentences = p.sanitizedContent
          .replaceAll(RegExp(r'\s+'), ' ')
          .split(RegExp(r'(?<=[.!?])\s+'))
          .map((s) => s.trim())
          .where((s) => s.length >= 12);
      for (final s in splitSentences) {
        sentences.add((sentence: s, citation: cite, passage: p));
      }
    }

    final definition = sentences.isNotEmpty
        ? '${sentences.first.sentence} ${sentences.first.citation}'
        : context.passages.first.sanitizedContent;

    final maxPoints = switch (scheme) {
      ExamMarkScheme.marks2 => 2,
      ExamMarkScheme.marks5 => 5,
      ExamMarkScheme.marks10 => 9,
      ExamMarkScheme.marks16 => 14,
    };

    final points = sentences
        .skip(1)
        .take(maxPoints)
        .map((e) => '${e.sentence} ${e.citation}')
        .toList();

    final diagramOutline = scheme.marks >= 5
        ? _buildFlowchartOutline(question: question, headings: headings, points: points)
        : '';

    final citations = <VerifiedCitation>[];
    final seenCite = <String>{};
    for (final p in context.passages) {
      final key = '${p.documentId}::${p.pageNumber}';
      if (seenCite.add(key)) {
        citations.add(
          VerifiedCitation(
            documentId: p.documentId,
            documentTitle: p.documentTitle,
            pageNumber: p.pageNumber,
            heading: p.heading,
            excerpt: p.sanitizedContent.length > 150
                ? '${p.sanitizedContent.substring(0, 150)}...'
                : p.sanitizedContent,
          ),
        );
      }
    }

    final buffer = StringBuffer()
      ..writeln('${scheme.marks}-Mark Examination Answer: $question')
      ..writeln()
      ..writeln('1. Definition / Introduction (Source Terminology Preserved):')
      ..writeln(definition);

    if (formulas.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('2. Key Formulas / Equations:');
      for (final f in formulas.take(5)) {
        buffer.writeln('• $f');
      }
    }

    if (points.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('${formulas.isNotEmpty ? "3" : "2"}. Structured Explanation:');
      for (final pt in points) {
        buffer.writeln('• $pt');
      }
    }

    if (diagramOutline.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('Concept Flowchart:');
      buffer.writeln(diagramOutline);
    }

    if (scheme.marks >= 10) {
      buffer.writeln();
      buffer.writeln('Summary / Conclusion:');
      buffer.writeln(
        'Together, these principles from ${citations.map((c) => c.documentTitle).toSet().join(', ')} establish the complete mechanism and practical role of the concept.',
      );
    }

    buffer.writeln();
    buffer.writeln('Verified Citations: ${citations.map((c) => c.formattedTag).join(' ')}');

    final sparseWarning = scheme.marks >= 10 && context.passages.length < 2
        ? 'Only ${context.passages.length} source passage matched; consider importing additional notes for full ${scheme.marks}-mark breadth.'
        : null;

    return ExamAnswerResult(
      question: question,
      scheme: scheme,
      definition: definition,
      keyPoints: points,
      formulas: formulas.toList(),
      diagramOutline: diagramOutline,
      formattedAnswer: buffer.toString().trim(),
      citations: citations,
      hasWarnings: sparseWarning != null,
      warning: sparseWarning,
    );
  }

  String _buildFlowchartOutline({
    required String question,
    required List<String> headings,
    required List<String> points,
  }) {
    final nodes = <String>[
      if (headings.isNotEmpty) ...headings.take(4) else question.replaceAll('?', ''),
    ];
    if (nodes.length < 2 && points.isNotEmpty) {
      for (final pt in points.take(3)) {
        final snippet = pt.split(' ').take(6).join(' ');
        nodes.add(snippet);
      }
    }
    return '[Core Concept: ${nodes.join(']  --->  [')}]';
  }
}

final examEngineServiceProvider = FutureProvider<ExamEngineService>((ref) async {
  final rag = await ref.watch(localRagEngineProvider.future);
  final metaRepo = await ref.watch(metadataRepositoryProvider.future);
  return ExamEngineService(ragEngine: rag, metadataRepository: metaRepo);
});
