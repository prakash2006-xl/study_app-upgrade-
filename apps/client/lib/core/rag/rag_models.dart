enum RagAnswerMode {
  myMaterials,
  learnMore,
  research,
}

enum QueryIntent {
  factual,
  comparison,
  summary,
  formulaOrDefinition,
  stepByStep,
  generalStudy,
}

class QuestionAnalysis {
  final String originalQuery;
  final List<String> keywords;
  final QueryIntent intent;
  final String? detectedSubjectId;
  final String? detectedSubjectName;
  final List<String> detectedTopicIds;
  final String? scopedDocumentId;

  const QuestionAnalysis({
    required this.originalQuery,
    required this.keywords,
    required this.intent,
    this.detectedSubjectId,
    this.detectedSubjectName,
    this.detectedTopicIds = const [],
    this.scopedDocumentId,
  });
}

class RetrievedPassage {
  final String chunkId;
  final String documentId;
  final String documentTitle;
  final int pageNumber;
  final String? heading;
  final String rawContent;
  final String sanitizedContent;
  final double keywordScore;
  final double semanticScore;
  final double combinedScore;
  final bool injectionDetected;
  final List<String> injectionPatterns;
  final String extractionStatus;

  const RetrievedPassage({
    required this.chunkId,
    required this.documentId,
    required this.documentTitle,
    required this.pageNumber,
    this.heading,
    required this.rawContent,
    required this.sanitizedContent,
    required this.keywordScore,
    this.semanticScore = 0.0,
    required this.combinedScore,
    this.injectionDetected = false,
    this.injectionPatterns = const [],
    this.extractionStatus = 'completed',
  });

  int get estimatedTokens => (sanitizedContent.length / 4).ceil().clamp(1, 10000);
}

class VerifiedCitation {
  final String documentId;
  final String documentTitle;
  final int pageNumber;
  final String? heading;
  final String excerpt;
  final bool verified;

  const VerifiedCitation({
    required this.documentId,
    required this.documentTitle,
    required this.pageNumber,
    this.heading,
    required this.excerpt,
    this.verified = true,
  });

  String get formattedTag => '[$documentTitle, p.$pageNumber]';
}

class BoundedRagContext {
  final List<RetrievedPassage> passages;
  final int totalTokensEstimated;
  final int droppedDuplicatesCount;
  final int droppedOverBudgetCount;
  final bool injectionWarningsPresent;
  final List<String> lowExtractionQualityDocs;

  const BoundedRagContext({
    required this.passages,
    required this.totalTokensEstimated,
    this.droppedDuplicatesCount = 0,
    this.droppedOverBudgetCount = 0,
    this.injectionWarningsPresent = false,
    this.lowExtractionQualityDocs = const [],
  });

  bool get isSufficient => passages.isNotEmpty;
}

class CitationValidationReport {
  final String validatedText;
  final List<VerifiedCitation> verifiedCitations;
  final List<String> rejectedCitationTags;

  const CitationValidationReport({
    required this.validatedText,
    required this.verifiedCitations,
    required this.rejectedCitationTags,
  });
}

class RagAnswerResult {
  final RagAnswerMode mode;
  final String query;
  final QuestionAnalysis analysis;
  final String primaryMaterialSection;
  final String? supplementarySection;
  final String? externalResearchSection;
  final String formattedAnswer;
  final List<VerifiedCitation> citations;
  final List<String> rejectedCitations;
  final bool isSupportedInMaterials;
  final List<String> warnings;

  const RagAnswerResult({
    required this.mode,
    required this.query,
    required this.analysis,
    required this.primaryMaterialSection,
    this.supplementarySection,
    this.externalResearchSection,
    required this.formattedAnswer,
    required this.citations,
    this.rejectedCitations = const [],
    required this.isSupportedInMaterials,
    this.warnings = const [],
  });
}
