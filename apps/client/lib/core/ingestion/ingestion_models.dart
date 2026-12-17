class ExtractedPageSegment {
  final int pageNumber;
  final String? heading;
  final String text;
  final List<String> tables;
  final List<String> formulas;
  final bool usedOcr;

  const ExtractedPageSegment({
    required this.pageNumber,
    this.heading,
    required this.text,
    this.tables = const [],
    this.formulas = const [],
    this.usedOcr = false,
  });

  bool get hasMeaningfulText => text.trim().length >= 20;
}

class DocumentValidationResult {
  final bool isValid;
  final String extension;
  final int fileSizeBytes;
  final String? error;

  const DocumentValidationResult({
    required this.isValid,
    required this.extension,
    required this.fileSizeBytes,
    this.error,
  });
}

class DocumentChunkRecord {
  final String id;
  final String documentId;
  final int pageNumber;
  final int chunkIndex;
  final String? heading;
  final String content;
  final int tokenEstimate;
  final DateTime createdAt;

  const DocumentChunkRecord({
    required this.id,
    required this.documentId,
    required this.pageNumber,
    required this.chunkIndex,
    this.heading,
    required this.content,
    required this.tokenEstimate,
    required this.createdAt,
  });

  factory DocumentChunkRecord.fromMap(Map<String, dynamic> map) {
    return DocumentChunkRecord(
      id: map['id'] as String,
      documentId: map['document_id'] as String,
      pageNumber: (map['page_number'] as int?) ?? 1,
      chunkIndex: (map['chunk_index'] as int?) ?? 0,
      heading: map['heading'] as String?,
      content: map['content'] as String,
      tokenEstimate: (map['token_estimate'] as int?) ?? 0,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'document_id': documentId,
      'page_number': pageNumber,
      'chunk_index': chunkIndex,
      'heading': heading,
      'content': content,
      'token_estimate': tokenEstimate,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }
}

class IngestionJobRecord {
  final String id;
  final String documentId;
  final String jobType;
  final String state;
  final double progress;
  final int attempts;
  final String? lastError;
  final String? checkpointJson;
  final DateTime createdAt;
  final DateTime updatedAt;

  const IngestionJobRecord({
    required this.id,
    required this.documentId,
    required this.jobType,
    required this.state,
    this.progress = 0.0,
    this.attempts = 0,
    this.lastError,
    this.checkpointJson,
    required this.createdAt,
    required this.updatedAt,
  });

  factory IngestionJobRecord.fromMap(Map<String, dynamic> map) {
    return IngestionJobRecord(
      id: map['id'] as String,
      documentId: map['document_id'] as String,
      jobType: map['job_type'] as String,
      state: map['state'] as String,
      progress: (map['progress'] as num?)?.toDouble() ?? 0.0,
      attempts: (map['attempts'] as int?) ?? 0,
      lastError: map['last_error'] as String?,
      checkpointJson: map['checkpoint_json'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'document_id': documentId,
      'job_type': jobType,
      'state': state,
      'progress': progress,
      'attempts': attempts,
      'last_error': lastError,
      'checkpoint_json': checkpointJson,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
    };
  }
}

class ClassificationAnalysis {
  final String predictedSubject;
  final String predictedUnit;
  final List<String> predictedTopics;
  final List<String> keywords;
  final String docType;
  final double confidence;
  final bool needsUserConfirmation;

  const ClassificationAnalysis({
    required this.predictedSubject,
    required this.predictedUnit,
    required this.predictedTopics,
    required this.keywords,
    required this.docType,
    required this.confidence,
    required this.needsUserConfirmation,
  });
}

class OfflineSearchHit {
  final String chunkId;
  final String documentId;
  final String documentTitle;
  final int pageNumber;
  final String? heading;
  final String snippet;
  final double score;

  const OfflineSearchHit({
    required this.chunkId,
    required this.documentId,
    required this.documentTitle,
    required this.pageNumber,
    this.heading,
    required this.snippet,
    this.score = 1.0,
  });
}

class IngestionOutcome {
  final String documentId;
  final String jobId;
  final bool success;
  final int pagesProcessed;
  final int chunksCreated;
  final bool usedOcr;
  final bool requiresReview;
  final ClassificationAnalysis? classification;
  final List<String> warnings;
  final String? error;

  const IngestionOutcome({
    required this.documentId,
    required this.jobId,
    required this.success,
    this.pagesProcessed = 0,
    this.chunksCreated = 0,
    this.usedOcr = false,
    this.requiresReview = false,
    this.classification,
    this.warnings = const [],
    this.error,
  });
}
