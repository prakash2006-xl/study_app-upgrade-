import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/database_provider.dart';
import '../metadata/metadata_repository.dart';
import '../rag/local_rag_engine.dart';
import '../rag/rag_models.dart';
import 'math_reasoning_helper.dart';
import 'tutor_models.dart';

/// Offline-capable Personal AI Study Tutor delivering grounded explanations,
/// step-by-step math reasoning, exam answers, chapter summaries, concept comparisons,
/// flashcard & quiz drafting, basic grading, and conversation follow-ups.
class LocalStudyTutor {
  final Database _db;
  final LocalRagEngine ragEngine;
  final MetadataRepository metadataRepository;
  final Uuid _uuid = const Uuid();

  LocalStudyTutor({
    required Database db,
    required this.ragEngine,
    required this.metadataRepository,
  }) : _db = db;

  /// Automatically infers the most suitable tutoring mode when the user sends free text.
  TutorTaskMode detectTaskMode(String query, {TutorTaskMode? explicitMode}) {
    if (explicitMode != null) return explicitMode;
    final lower = query.toLowerCase();

    if (RegExp(r'\b(2[\s-]?mark|short exam|brief definition)\b').hasMatch(lower)) {
      return TutorTaskMode.shortExamAnswer;
    }
    if (RegExp(r'\b(5[\s-]?mark|medium exam|structured answer)\b').hasMatch(lower)) {
      return TutorTaskMode.mediumExamAnswer;
    }
    if (RegExp(r'\b(flashcard|flashcards|make cards)\b').hasMatch(lower)) {
      return TutorTaskMode.flashcards;
    }
    if (RegExp(r'\b(quiz|mcq|test me|practice questions)\b').hasMatch(lower)) {
      return TutorTaskMode.quiz;
    }
    if (RegExp(r'\b(summarize|summary|chapter overview)\b').hasMatch(lower)) {
      return TutorTaskMode.chapterSummary;
    }
    if (RegExp(r'\b(compare|contrast|difference between|vs)\b').hasMatch(lower)) {
      return TutorTaskMode.compareConcepts;
    }
    if (RegExp(r'\b(simplify|simple terms|eli5|for a beginner)\b').hasMatch(lower)) {
      return TutorTaskMode.simplify;
    }
    if (RegExp(r'(\d+\s*[\+\-\*/\^=]\s*\d+|x\^2|derivative of|d/dx|\d+%\s*of\s*\d+|\bsolve\b)')
        .hasMatch(lower)) {
      return TutorTaskMode.stepByStepMath;
    }
    if (RegExp(r'\b(explain|what is|how does|why does)\b').hasMatch(lower)) {
      return TutorTaskMode.explain;
    }
    return TutorTaskMode.documentQa;
  }

  Future<String> _resolveConversationId({
    String? conversationId,
    String? documentId,
    String? topicId,
    required String initialTitle,
    required String mode,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (conversationId != null && conversationId.isNotEmpty) {
      final rows = await _db.query(
        'conversations',
        where: 'id = ?',
        whereArgs: [conversationId],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        await _db.update(
          'conversations',
          {'updated_at': nowMs},
          where: 'id = ?',
          whereArgs: [conversationId],
        );
        return conversationId;
      }
    }

    final id = conversationId ?? _uuid.v4();
    await _db.insert('conversations', {
      'id': id,
      'document_id': documentId,
      'topic_id': topicId,
      'title': initialTitle.length > 60 ? initialTitle.substring(0, 60) : initialTitle,
      'mode': mode,
      'created_at': nowMs,
      'updated_at': nowMs,
    });
    return id;
  }

  Future<List<TutorMessageRecord>> getConversationHistory(String conversationId) async {
    final rows = await _db.query(
      'messages',
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
      orderBy: 'created_at ASC',
    );
    return rows.map(TutorMessageRecord.fromMap).toList();
  }

  /// Resolves follow-up queries ("simplify that", "make flashcards from it") using the
  /// previous user query in the same conversation thread.
  Future<String> resolveFollowUpQuery(String rawQuery, String? conversationId) async {
    final trimmed = rawQuery.trim();
    if (conversationId == null || conversationId.isEmpty) return trimmed;
    final lower = trimmed.toLowerCase();
    final isShortFollowUp = trimmed.split(RegExp(r'\s+')).length <= 6 &&
        RegExp(r'\b(that|it|this|more|example|simplify|flashcards|quiz|summarize)\b').hasMatch(lower);
    if (!isShortFollowUp) return trimmed;

    final history = await getConversationHistory(conversationId);
    for (int i = history.length - 1; i >= 0; i--) {
      if (history[i].sender == 'user' && history[i].content.trim() != trimmed) {
        return '$trimmed (Topic context: ${history[i].content})';
      }
    }
    return trimmed;
  }

  Future<TutorResponse> respond({
    required String query,
    TutorTaskMode? explicitMode,
    RagAnswerMode ragMode = RagAnswerMode.myMaterials,
    String? conversationId,
    String? documentId,
    String? topicId,
  }) async {
    final sw = Stopwatch()..start();
    final mode = detectTaskMode(query, explicitMode: explicitMode);
    final effectiveQuery = await resolveFollowUpQuery(query, conversationId);

    final convId = await _resolveConversationId(
      conversationId: conversationId,
      documentId: documentId,
      topicId: topicId,
      initialTitle: query,
      mode: ragMode.name,
    );

    await _saveMessage(
      conversationId: convId,
      sender: 'user',
      content: query,
    );

    // Step-by-step Mathematics branch
    if (mode == TutorTaskMode.stepByStepMath) {
      final mathResult = MathReasoningHelper.solve(effectiveQuery);
      if (mathResult.solved) {
        final answer = StringBuffer()
          ..writeln('Step-by-Step Mathematical Solution:')
          ..writeln(mathResult.summary)
          ..writeln();
        for (final step in mathResult.steps) {
          answer.writeln('• $step');
        }
        sw.stop();
        final text = answer.toString().trim();
        await _saveMessage(
          conversationId: convId,
          sender: 'tutor',
          content: text,
          provider: 'local_math_tutor',
        );
        return TutorResponse(
          conversationId: convId,
          taskMode: mode,
          answerText: text,
          steps: mathResult.steps,
          isSupportedInMaterials: true,
          latencyMs: sw.elapsedMilliseconds,
        );
      }
      // Fall through to check if problem relates to retrieved document notes,
      // while recording math scope limitation honestly.
    }

    final ragResult = await ragEngine.answerQuestion(
      query: effectiveQuery,
      mode: ragMode,
      documentId: documentId,
      topicId: topicId,
      allowExternalResearch: false,
    );

    if (mode == TutorTaskMode.stepByStepMath && !ragResult.isSupportedInMaterials) {
      sw.stop();
      const notice =
          'This problem is outside the local tutor\'s deterministic math engine and no matching derivation was found in your imported materials.';
      final text =
          '$notice You can escalate this query to an authorized cloud model for full symbolic reasoning.';
      await _saveMessage(
        conversationId: convId,
        sender: 'tutor',
        content: text,
        provider: 'local_study_tutor',
      );
      return TutorResponse(
        conversationId: convId,
        taskMode: mode,
        answerText: text,
        isSupportedInMaterials: false,
        exceedsLocalCapability: true,
        offerCloudEscalation: true,
        limitationNotice: notice,
        latencyMs: sw.elapsedMilliseconds,
      );
    }

    if (!ragResult.isSupportedInMaterials && ragMode == RagAnswerMode.myMaterials) {
      sw.stop();
      const notice =
          'Not covered in your imported study materials. No local passages matched reliably enough to answer without inventing information.';
      await _saveMessage(
        conversationId: convId,
        sender: 'tutor',
        content: ragResult.formattedAnswer,
        provider: 'local_study_tutor',
      );
      return TutorResponse(
        conversationId: convId,
        taskMode: mode,
        answerText: ragResult.formattedAnswer,
        isSupportedInMaterials: false,
        exceedsLocalCapability: true,
        offerCloudEscalation: true,
        limitationNotice: notice,
        latencyMs: sw.elapsedMilliseconds,
      );
    }

    final context = await ragEngine.retrieveContext(
      query: effectiveQuery,
      documentId: documentId,
      topicId: topicId,
    );

    final cards = <GeneratedFlashcardDraft>[];
    final questions = <GeneratedQuizDraft>[];
    final steps = <String>[];
    late final String formatted;

    switch (mode) {
      case TutorTaskMode.simplify:
        formatted = _buildSimplifiedExplanation(context.passages);
        break;
      case TutorTaskMode.chapterSummary:
        formatted = _buildChapterSummary(context.passages);
        break;
      case TutorTaskMode.shortExamAnswer:
        formatted = _buildExamAnswer(context.passages, marks: 2);
        break;
      case TutorTaskMode.mediumExamAnswer:
        formatted = _buildExamAnswer(context.passages, marks: 5);
        break;
      case TutorTaskMode.flashcards:
        cards.addAll(_generateFlashcards(context.passages));
        formatted = _formatFlashcards(cards);
        break;
      case TutorTaskMode.quiz:
        questions.addAll(_generateQuizQuestions(context.passages));
        formatted = _formatQuiz(questions);
        break;
      case TutorTaskMode.compareConcepts:
      case TutorTaskMode.explain:
      case TutorTaskMode.documentQa:
      case TutorTaskMode.stepByStepMath:
      case TutorTaskMode.gradeAnswer:
        formatted = ragResult.formattedAnswer;
        break;
    }

    sw.stop();
    await _saveMessage(
      conversationId: convId,
      sender: 'tutor',
      content: formatted,
      citationTags: ragResult.citations.map((c) => c.formattedTag).toList(),
      provider: 'local_study_tutor',
    );

    return TutorResponse(
      conversationId: convId,
      taskMode: mode,
      answerText: formatted,
      steps: steps,
      citations: ragResult.citations,
      flashcards: cards,
      quizQuestions: questions,
      isSupportedInMaterials: ragResult.isSupportedInMaterials,
      latencyMs: sw.elapsedMilliseconds,
    );
  }

  /// Evaluates a student's short answer against verified retrieved reference passages.
  Future<TutorGradeResult> gradeStudentAnswer({
    required String question,
    required String studentAnswer,
    String? documentId,
  }) async {
    final context = await ragEngine.retrieveContext(
      query: question,
      documentId: documentId,
    );
    if (context.passages.isEmpty) {
      return const TutorGradeResult(
        scoreFraction: 0.0,
        matchedKeyTerms: [],
        missedKeyTerms: [],
        feedback: 'Cannot grade deterministically: no reference passage found in imported materials.',
        citations: [],
      );
    }

    final refTerms = _extractMeaningfulWords(
      context.passages.map((p) => p.sanitizedContent).join(' '),
    ).take(10).toList();
    final studentLower = studentAnswer.toLowerCase();

    final matched = refTerms.where(studentLower.contains).toList();
    final missed = refTerms.where((t) => !studentLower.contains(t)).toList();
    final score = refTerms.isEmpty ? 0.0 : (matched.length / refTerms.length).clamp(0.0, 1.0);

    final citations = context.passages
        .map(
          (p) => VerifiedCitation(
            documentId: p.documentId,
            documentTitle: p.documentTitle,
            pageNumber: p.pageNumber,
            heading: p.heading,
            excerpt: p.sanitizedContent.length > 140
                ? '${p.sanitizedContent.substring(0, 140)}...'
                : p.sanitizedContent,
          ),
        )
        .toList();

    return TutorGradeResult(
      scoreFraction: score,
      matchedKeyTerms: matched,
      missedKeyTerms: missed.take(5).toList(),
      feedback:
          'Concept coverage: ${(score * 100).round()}% (${matched.length}/${refTerms.length} reference terms matched). '
          '${missed.isEmpty ? "Strong alignment with study materials." : "Review missed key concepts: ${missed.take(4).join(', ')}."} '
          'Sources: ${citations.map((c) => c.formattedTag).join(' ')}',
      citations: citations,
    );
  }

  String _buildSimplifiedExplanation(List<RetrievedPassage> passages) {
    final buffer = StringBuffer()..writeln('Simple Study Breakdown:');
    for (final p in passages.take(3)) {
      final firstSentence = p.sanitizedContent
          .split(RegExp(r'(?<=[.!?])\s+|\n'))
          .map((s) => s.trim())
          .firstWhere((s) => s.length > 10, orElse: () => p.sanitizedContent);
      final topicLabel = p.heading ?? p.documentTitle;
      buffer.writeln('• In simple terms ($topicLabel): $firstSentence [${p.documentTitle}, p.${p.pageNumber}]');
    }
    return buffer.toString().trim();
  }

  String _buildChapterSummary(List<RetrievedPassage> passages) {
    final buffer = StringBuffer()..writeln('Chapter / Section Summary:');
    for (final p in passages) {
      final heading = p.heading != null ? '${p.heading}: ' : '';
      final excerpt = p.sanitizedContent.length > 220
          ? '${p.sanitizedContent.substring(0, 220).trim()}...'
          : p.sanitizedContent;
      buffer.writeln('• $heading$excerpt [${p.documentTitle}, p.${p.pageNumber}]');
    }
    return buffer.toString().trim();
  }

  String _buildExamAnswer(List<RetrievedPassage> passages, {required int marks}) {
    final buffer = StringBuffer()..writeln('Structured $marks-Mark Exam Answer (Source Terminology Preserved):');
    if (passages.isEmpty) {
      return 'Insufficient grounded passages for a $marks-mark answer.';
    }
    final primary = passages.first;
    buffer.writeln('Definition / Core Principle:');
    buffer.writeln('${_firstSentences(primary.sanitizedContent, 2)} [${primary.documentTitle}, p.${primary.pageNumber}]');

    if (marks >= 5) {
      buffer.writeln();
      buffer.writeln('Key Elaboration & Formulas:');
      for (final p in passages.take(4)) {
        buffer.writeln('• ${_firstSentences(p.sanitizedContent, 2)} [${p.documentTitle}, p.${p.pageNumber}]');
      }
    }
    return buffer.toString().trim();
  }

  List<GeneratedFlashcardDraft> _generateFlashcards(List<RetrievedPassage> passages) {
    final drafts = <GeneratedFlashcardDraft>[];
    for (final p in passages.take(4)) {
      final front = p.heading != null && p.heading!.trim().isNotEmpty
          ? 'Explain: ${p.heading}'
          : 'Key Concept from ${p.documentTitle} (p.${p.pageNumber})';
      final back = _firstSentences(p.sanitizedContent, 2);
      drafts.add(
        GeneratedFlashcardDraft(
          front: front,
          back: back,
          citation: '[${p.documentTitle}, p.${p.pageNumber}]',
        ),
      );
    }
    return drafts;
  }

  List<GeneratedQuizDraft> _generateQuizQuestions(List<RetrievedPassage> passages) {
    final drafts = <GeneratedQuizDraft>[];
    for (final p in passages.take(3)) {
      final answerSentence = _firstSentences(p.sanitizedContent, 1);
      final titleLabel = p.heading ?? 'page ${p.pageNumber} of ${p.documentTitle}';
      drafts.add(
        GeneratedQuizDraft(
          prompt: 'According to $titleLabel, what is the core principle described?',
          options: [
            answerSentence,
            'None of the imported sections reference this concept.',
            'It only applies when entropy equals absolute zero.',
          ],
          correctAnswer: answerSentence,
          explanation: 'Verified in [${p.documentTitle}, p.${p.pageNumber}].',
          citation: '[${p.documentTitle}, p.${p.pageNumber}]',
        ),
      );
    }
    return drafts;
  }

  String _formatFlashcards(List<GeneratedFlashcardDraft> cards) {
    final buffer = StringBuffer()..writeln('Generated Study Flashcards (${cards.length}):');
    for (int i = 0; i < cards.length; i++) {
      buffer.writeln('${i + 1}. Q: ${cards[i].front}');
      buffer.writeln('   A: ${cards[i].back} ${cards[i].citation ?? ''}');
    }
    return buffer.toString().trim();
  }

  String _formatQuiz(List<GeneratedQuizDraft> questions) {
    final buffer = StringBuffer()..writeln('Generated Offline Practice Quiz (${questions.length} Qs):');
    for (int i = 0; i < questions.length; i++) {
      final q = questions[i];
      buffer.writeln('${i + 1}. ${q.prompt}');
      buffer.writeln('   Answer: ${q.correctAnswer} (${q.explanation})');
    }
    return buffer.toString().trim();
  }

  Future<void> _saveMessage({
    required String conversationId,
    required String sender,
    required String content,
    List<String> citationTags = const [],
    String? provider,
  }) async {
    await _db.insert('messages', {
      'id': _uuid.v4(),
      'conversation_id': conversationId,
      'sender': sender,
      'content': content,
      'citations_json': citationTags.isEmpty ? null : jsonEncode(citationTags),
      'provider': provider,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  static String _firstSentences(String text, int count) {
    final parts = text
        .replaceAll(RegExp(r'\s+'), ' ')
        .split(RegExp(r'(?<=[.!?])\s+'))
        .where((s) => s.trim().isNotEmpty)
        .toList();
    if (parts.isEmpty) return text.trim();
    return parts.take(count).join(' ').trim();
  }

  static List<String> _extractMeaningfulWords(String text) {
    const ignore = {
      'the', 'and', 'for', 'with', 'that', 'this', 'from', 'are', 'was',
      'into', 'your', 'page', 'note', 'study', 'uses', 'used', 'which',
    };
    return text
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]+'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 4 && !ignore.contains(w))
        .toSet()
        .toList();
  }
}

final localStudyTutorProvider = FutureProvider<LocalStudyTutor>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  final rag = await ref.watch(localRagEngineProvider.future);
  final metaRepo = await ref.watch(metadataRepositoryProvider.future);
  return LocalStudyTutor(
    db: db,
    ragEngine: rag,
    metadataRepository: metaRepo,
  );
});
