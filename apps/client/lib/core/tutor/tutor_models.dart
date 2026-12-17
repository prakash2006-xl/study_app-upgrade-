import 'dart:convert';
import '../rag/rag_models.dart';

enum TutorTaskMode {
  documentQa,
  explain,
  simplify,
  stepByStepMath,
  chapterSummary,
  shortExamAnswer,
  mediumExamAnswer,
  compareConcepts,
  flashcards,
  quiz,
  gradeAnswer,
}

class GeneratedFlashcardDraft {
  final String front;
  final String back;
  final String? citation;

  const GeneratedFlashcardDraft({
    required this.front,
    required this.back,
    this.citation,
  });
}

class GeneratedQuizDraft {
  final String prompt;
  final List<String> options;
  final String correctAnswer;
  final String explanation;
  final String? citation;

  const GeneratedQuizDraft({
    required this.prompt,
    this.options = const [],
    required this.correctAnswer,
    required this.explanation,
    this.citation,
  });
}

class TutorGradeResult {
  final double scoreFraction;
  final List<String> matchedKeyTerms;
  final List<String> missedKeyTerms;
  final String feedback;
  final List<VerifiedCitation> citations;

  const TutorGradeResult({
    required this.scoreFraction,
    required this.matchedKeyTerms,
    required this.missedKeyTerms,
    required this.feedback,
    required this.citations,
  });
}

class TutorConversationRecord {
  final String id;
  final String? documentId;
  final String? topicId;
  final String title;
  final String mode;
  final DateTime createdAt;
  final DateTime updatedAt;

  const TutorConversationRecord({
    required this.id,
    this.documentId,
    this.topicId,
    required this.title,
    required this.mode,
    required this.createdAt,
    required this.updatedAt,
  });

  factory TutorConversationRecord.fromMap(Map<String, dynamic> map) {
    return TutorConversationRecord(
      id: map['id'] as String,
      documentId: map['document_id'] as String?,
      topicId: map['topic_id'] as String?,
      title: map['title'] as String,
      mode: (map['mode'] as String?) ?? 'my_materials',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
    );
  }
}

class TutorMessageRecord {
  final String id;
  final String conversationId;
  final String sender;
  final String content;
  final List<String> citationTags;
  final String? provider;
  final DateTime createdAt;

  const TutorMessageRecord({
    required this.id,
    required this.conversationId,
    required this.sender,
    required this.content,
    this.citationTags = const [],
    this.provider,
    required this.createdAt,
  });

  factory TutorMessageRecord.fromMap(Map<String, dynamic> map) {
    List<String> tags = const [];
    final raw = map['citations_json'] as String?;
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          tags = decoded.map((e) => e.toString()).toList();
        }
      } catch (_) {}
    }
    return TutorMessageRecord(
      id: map['id'] as String,
      conversationId: map['conversation_id'] as String,
      sender: map['sender'] as String,
      content: map['content'] as String,
      citationTags: tags,
      provider: map['provider'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }
}

class TutorResponse {
  final String conversationId;
  final TutorTaskMode taskMode;
  final String answerText;
  final List<String> steps;
  final List<VerifiedCitation> citations;
  final List<GeneratedFlashcardDraft> flashcards;
  final List<GeneratedQuizDraft> quizQuestions;
  final bool isSupportedInMaterials;
  final bool exceedsLocalCapability;
  final bool offerCloudEscalation;
  final String? limitationNotice;
  final int latencyMs;

  const TutorResponse({
    required this.conversationId,
    required this.taskMode,
    required this.answerText,
    this.steps = const [],
    this.citations = const [],
    this.flashcards = const [],
    this.quizQuestions = const [],
    required this.isSupportedInMaterials,
    this.exceedsLocalCapability = false,
    this.offerCloudEscalation = false,
    this.limitationNotice,
    this.latencyMs = 0,
  });
}

class TutorBenchmarkCaseResult {
  final String caseId;
  final String category;
  final bool passed;
  final bool citationAccurate;
  final bool hallucinated;
  final int latencyMs;
  final String detail;

  const TutorBenchmarkCaseResult({
    required this.caseId,
    required this.category,
    required this.passed,
    required this.citationAccurate,
    required this.hallucinated,
    required this.latencyMs,
    required this.detail,
  });
}

class TutorBenchmarkReport {
  final List<TutorBenchmarkCaseResult> cases;
  final double correctnessRate;
  final double citationAccuracyRate;
  final double hallucinationRate;
  final double averageLatencyMs;
  final int estimatedHeapMb;

  const TutorBenchmarkReport({
    required this.cases,
    required this.correctnessRate,
    required this.citationAccuracyRate,
    required this.hallucinationRate,
    required this.averageLatencyMs,
    required this.estimatedHeapMb,
  });
}
