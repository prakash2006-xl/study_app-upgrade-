import 'dart:convert';
import '../database/document_repository.dart';

const int kManifestSchemaVersion = 1;
const String kDefaultManifestLibraryId = 'local-study-library';

const Set<String> kKnowledgeRelationshipTypes = {
  'prerequisite',
  'related_to',
  'part_of',
  'contrasts_with',
  'explained_by',
  'requires_revision',
};

class StudySubject {
  final String id;
  final String name;
  final String? description;
  final String? colorHex;
  final DateTime createdAt;
  final DateTime updatedAt;

  const StudySubject({
    required this.id,
    required this.name,
    this.description,
    this.colorHex,
    required this.createdAt,
    required this.updatedAt,
  });

  factory StudySubject.fromMap(Map<String, dynamic> map) {
    return StudySubject(
      id: map['id'] as String,
      name: map['name'] as String,
      description: map['description'] as String?,
      colorHex: map['color_hex'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'color_hex': colorHex,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
    };
  }

  Map<String, dynamic> toManifestJson() {
    return {
      'id': id,
      'name': name,
      if (description != null) 'description': description,
      if (colorHex != null) 'color_hex': colorHex,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }
}

class StudyUnit {
  final String id;
  final String subjectId;
  final String name;
  final int orderIndex;
  final DateTime createdAt;

  const StudyUnit({
    required this.id,
    required this.subjectId,
    required this.name,
    this.orderIndex = 0,
    required this.createdAt,
  });

  factory StudyUnit.fromMap(Map<String, dynamic> map) {
    return StudyUnit(
      id: map['id'] as String,
      subjectId: map['subject_id'] as String,
      name: map['name'] as String,
      orderIndex: (map['order_index'] as int?) ?? 0,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'subject_id': subjectId,
      'name': name,
      'order_index': orderIndex,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }

  Map<String, dynamic> toManifestJson() {
    return {
      'id': id,
      'subject_id': subjectId,
      'name': name,
      'order_index': orderIndex,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }
}

class StudyTopic {
  final String id;
  final String? unitId;
  final String? parentTopicId;
  final String name;
  final String? summary;
  final DateTime createdAt;

  const StudyTopic({
    required this.id,
    this.unitId,
    this.parentTopicId,
    required this.name,
    this.summary,
    required this.createdAt,
  });

  bool get isSubtopic => parentTopicId != null && parentTopicId!.isNotEmpty;

  factory StudyTopic.fromMap(Map<String, dynamic> map) {
    return StudyTopic(
      id: map['id'] as String,
      unitId: map['unit_id'] as String?,
      parentTopicId: map['parent_topic_id'] as String?,
      name: map['name'] as String,
      summary: map['summary'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'unit_id': unitId,
      'parent_topic_id': parentTopicId,
      'name': name,
      'summary': summary,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }

  Map<String, dynamic> toManifestJson() {
    return {
      'id': id,
      if (unitId != null) 'unit_id': unitId,
      if (parentTopicId != null) 'parent_topic_id': parentTopicId,
      'name': name,
      if (summary != null) 'summary': summary,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }
}

class DocumentTopicLink {
  final String id;
  final String documentId;
  final String topicId;
  final double confidence;
  final bool isUserConfirmed;
  final String source;
  final DateTime createdAt;

  const DocumentTopicLink({
    required this.id,
    required this.documentId,
    required this.topicId,
    this.confidence = 1.0,
    this.isUserConfirmed = false,
    this.source = 'auto',
    required this.createdAt,
  });

  factory DocumentTopicLink.fromMap(Map<String, dynamic> map) {
    return DocumentTopicLink(
      id: map['id'] as String,
      documentId: map['document_id'] as String,
      topicId: map['topic_id'] as String,
      confidence: (map['confidence'] as num?)?.toDouble() ?? 1.0,
      isUserConfirmed: ((map['is_user_confirmed'] as int?) ?? 0) == 1,
      source: (map['source'] as String?) ?? 'auto',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'document_id': documentId,
      'topic_id': topicId,
      'confidence': confidence,
      'is_user_confirmed': isUserConfirmed ? 1 : 0,
      'source': source,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }

  Map<String, dynamic> toManifestJson() {
    return {
      'id': id,
      'topic_id': topicId,
      'confidence': confidence,
      'is_user_confirmed': isUserConfirmed,
      'source': source,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }
}

class ClassificationResultRecord {
  final String id;
  final String documentId;
  final String? predictedSubject;
  final String? predictedUnit;
  final List<String> predictedTopics;
  final List<String> keywords;
  final String? docType;
  final double confidence;
  final String status;
  final DateTime createdAt;

  const ClassificationResultRecord({
    required this.id,
    required this.documentId,
    this.predictedSubject,
    this.predictedUnit,
    this.predictedTopics = const [],
    this.keywords = const [],
    this.docType,
    this.confidence = 0.0,
    this.status = 'pending_review',
    required this.createdAt,
  });

  factory ClassificationResultRecord.fromMap(Map<String, dynamic> map) {
    return ClassificationResultRecord(
      id: map['id'] as String,
      documentId: map['document_id'] as String,
      predictedSubject: map['predicted_subject'] as String?,
      predictedUnit: map['predicted_unit'] as String?,
      predictedTopics: _decodeStringList(map['predicted_topics_json'] as String?),
      keywords: _decodeStringList(map['keywords_json'] as String?),
      docType: map['doc_type'] as String?,
      confidence: (map['confidence'] as num?)?.toDouble() ?? 0.0,
      status: (map['status'] as String?) ?? 'pending_review',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'document_id': documentId,
      'predicted_subject': predictedSubject,
      'predicted_unit': predictedUnit,
      'predicted_topics_json': jsonEncode(predictedTopics),
      'keywords_json': jsonEncode(keywords),
      'doc_type': docType,
      'confidence': confidence,
      'status': status,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }

  static List<String> _decodeStringList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.map((e) => e.toString()).toList();
      }
    } catch (_) {}
    return const [];
  }
}

class DocumentVersionRecord {
  final String id;
  final String documentId;
  final int versionNumber;
  final String contentHash;
  final String relativePath;
  final DateTime createdAt;

  const DocumentVersionRecord({
    required this.id,
    required this.documentId,
    required this.versionNumber,
    required this.contentHash,
    required this.relativePath,
    required this.createdAt,
  });

  factory DocumentVersionRecord.fromMap(Map<String, dynamic> map) {
    return DocumentVersionRecord(
      id: map['id'] as String,
      documentId: map['document_id'] as String,
      versionNumber: (map['version_number'] as int?) ?? 1,
      contentHash: (map['content_hash'] as String?) ?? '',
      relativePath: (map['relative_path'] as String?) ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'document_id': documentId,
      'version_number': versionNumber,
      'content_hash': contentHash,
      'relative_path': relativePath,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }
}

class DocumentPermissionRecord {
  final String id;
  final String documentId;
  final bool allowLocalAi;
  final bool allowCloudAi;
  final DateTime updatedAt;

  const DocumentPermissionRecord({
    required this.id,
    required this.documentId,
    this.allowLocalAi = true,
    this.allowCloudAi = false,
    required this.updatedAt,
  });

  factory DocumentPermissionRecord.fromMap(Map<String, dynamic> map) {
    return DocumentPermissionRecord(
      id: map['id'] as String,
      documentId: map['document_id'] as String,
      allowLocalAi: ((map['allow_local_ai'] as int?) ?? 1) == 1,
      allowCloudAi: ((map['allow_cloud_ai'] as int?) ?? 0) == 1,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'document_id': documentId,
      'allow_local_ai': allowLocalAi ? 1 : 0,
      'allow_cloud_ai': allowCloudAi ? 1 : 0,
      'updated_at': updatedAt.millisecondsSinceEpoch,
    };
  }
}

class KnowledgeRelationshipRecord {
  final String id;
  final String sourceTopicId;
  final String targetTopicId;
  final String relationshipType;
  final double weight;
  final DateTime createdAt;

  const KnowledgeRelationshipRecord({
    required this.id,
    required this.sourceTopicId,
    required this.targetTopicId,
    required this.relationshipType,
    this.weight = 1.0,
    required this.createdAt,
  });

  factory KnowledgeRelationshipRecord.fromMap(Map<String, dynamic> map) {
    return KnowledgeRelationshipRecord(
      id: map['id'] as String,
      sourceTopicId: map['source_topic_id'] as String,
      targetTopicId: map['target_topic_id'] as String,
      relationshipType: map['relationship_type'] as String,
      weight: (map['weight'] as num?)?.toDouble() ?? 1.0,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'source_topic_id': sourceTopicId,
      'target_topic_id': targetTopicId,
      'relationship_type': relationshipType,
      'weight': weight,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }

  Map<String, dynamic> toManifestJson() {
    return {
      'id': id,
      'source_topic_id': sourceTopicId,
      'target_topic_id': targetTopicId,
      'relationship_type': relationshipType,
      'weight': weight,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }
}

class ResolvedTopicContext {
  final StudyTopic topic;
  final StudyUnit? unit;
  final StudySubject? subject;
  final DocumentTopicLink link;

  const ResolvedTopicContext({
    required this.topic,
    this.unit,
    this.subject,
    required this.link,
  });
}

class DocumentMetadataBundle {
  final Document document;
  final String? folderName;
  final List<ResolvedTopicContext> topics;
  final ClassificationResultRecord? latestClassification;
  final DocumentPermissionRecord permissions;
  final List<DocumentVersionRecord> versions;
  final List<KnowledgeRelationshipRecord> relatedTopicEdges;

  const DocumentMetadataBundle({
    required this.document,
    this.folderName,
    required this.topics,
    this.latestClassification,
    required this.permissions,
    required this.versions,
    required this.relatedTopicEdges,
  });

  /// Returns a compact, path-safe, secret-free metadata map for Local/Cloud AI adapters.
  Map<String, dynamic> toAiSafeMap() {
    return {
      'document_id': document.id,
      'title': document.title,
      'file_type': document.fileType,
      'page_count': document.pageCount,
      'extraction_status': document.extractionStatus,
      'indexing_status': document.indexingStatus,
      'folder_name': folderName,
      'topics': topics
          .map((t) => {
                'topic_id': t.topic.id,
                'topic_name': t.topic.name,
                'unit_name': t.unit?.name,
                'subject_name': t.subject?.name,
                'confidence': t.link.confidence,
                'user_confirmed': t.link.isUserConfirmed,
              })
          .toList(),
      if (latestClassification != null)
        'classification': {
          'predicted_subject': latestClassification!.predictedSubject,
          'predicted_unit': latestClassification!.predictedUnit,
          'keywords': latestClassification!.keywords,
          'confidence': latestClassification!.confidence,
          'status': latestClassification!.status,
        },
    };
  }
}

class StaleDocumentFinding {
  final String documentId;
  final String title;
  final String reason;
  final String? storedHash;
  final String? diskHash;

  const StaleDocumentFinding({
    required this.documentId,
    required this.title,
    required this.reason,
    this.storedHash,
    this.diskHash,
  });
}

class DuplicateDocumentGroup {
  final String contentHash;
  final List<Document> documents;

  const DuplicateDocumentGroup({
    required this.contentHash,
    required this.documents,
  });
}

class ManifestDocumentEntry {
  final String id;
  final String title;
  final String? fileType;
  final String? contentHash;
  final String relativePath;
  final String? folderId;
  final int pageCount;
  final List<DocumentTopicLink> topicAssociations;
  final double classificationConfidence;
  final String extractionStatus;
  final String indexingStatus;
  final bool allowLocalAi;
  final bool allowCloudAi;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ManifestDocumentEntry({
    required this.id,
    required this.title,
    this.fileType,
    this.contentHash,
    required this.relativePath,
    this.folderId,
    this.pageCount = 0,
    this.topicAssociations = const [],
    this.classificationConfidence = 0.0,
    this.extractionStatus = 'pending',
    this.indexingStatus = 'pending',
    this.allowLocalAi = true,
    this.allowCloudAi = false,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'file_type': fileType,
      'content_hash': contentHash,
      'relative_path': relativePath,
      if (folderId != null) 'folder_id': folderId,
      'page_count': pageCount,
      'topic_associations': topicAssociations.map((e) => e.toManifestJson()).toList(),
      'classification_confidence': classificationConfidence,
      'extraction_status': extractionStatus,
      'indexing_status': indexingStatus,
      'allow_local_ai': allowLocalAi,
      'allow_cloud_ai': allowCloudAi,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }
}

class KnowledgeManifest {
  final int schemaVersion;
  final String libraryId;
  final DateTime lastUpdated;
  final List<StudySubject> subjects;
  final List<StudyUnit> units;
  final List<StudyTopic> topics;
  final List<ManifestDocumentEntry> documents;
  final List<KnowledgeRelationshipRecord> relationships;

  const KnowledgeManifest({
    this.schemaVersion = kManifestSchemaVersion,
    this.libraryId = kDefaultManifestLibraryId,
    required this.lastUpdated,
    this.subjects = const [],
    this.units = const [],
    this.topics = const [],
    this.documents = const [],
    this.relationships = const [],
  });

  Map<String, dynamic> toJson() {
    return {
      'schema_version': schemaVersion,
      'library_id': libraryId,
      'last_updated': lastUpdated.toUtc().toIso8601String(),
      'subjects': subjects.map((s) => s.toManifestJson()).toList(),
      'units': units.map((u) => u.toManifestJson()).toList(),
      'topics': topics.map((t) => t.toManifestJson()).toList(),
      'documents': documents.map((d) => d.toJson()).toList(),
      'relationships': relationships.map((r) => r.toManifestJson()).toList(),
    };
  }

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}

class ManifestValidationResult {
  final bool isValid;
  final int? schemaVersion;
  final bool wasMigrated;
  final List<String> errors;
  final List<String> warnings;

  const ManifestValidationResult({
    required this.isValid,
    this.schemaVersion,
    this.wasMigrated = false,
    this.errors = const [],
    this.warnings = const [],
  });
}

enum ManifestSyncState {
  inSync,
  manifestMissing,
  manifestCorrupt,
  databaseAhead,
  manifestDifferent,
}

class ManifestSyncReport {
  final ManifestSyncState state;
  final String summary;
  final int databaseDocumentCount;
  final int manifestDocumentCount;
  final int databaseTopicCount;
  final int manifestTopicCount;
  final bool recoveredFromBackupOrTemp;

  const ManifestSyncReport({
    required this.state,
    required this.summary,
    required this.databaseDocumentCount,
    required this.manifestDocumentCount,
    required this.databaseTopicCount,
    required this.manifestTopicCount,
    this.recoveredFromBackupOrTemp = false,
  });
}

enum ManifestConflictStrategy {
  mergeNonDestructive,
  replaceExistingWithApproval,
}

class ManifestImportPreview {
  final ManifestValidationResult validation;
  final int incomingSubjects;
  final int incomingUnits;
  final int incomingTopics;
  final int incomingDocuments;
  final int incomingRelationships;
  final int conflictingDocuments;
  final bool requiresExplicitApproval;

  const ManifestImportPreview({
    required this.validation,
    this.incomingSubjects = 0,
    this.incomingUnits = 0,
    this.incomingTopics = 0,
    this.incomingDocuments = 0,
    this.incomingRelationships = 0,
    this.conflictingDocuments = 0,
    this.requiresExplicitApproval = true,
  });
}

class ManifestImportResult {
  final bool applied;
  final bool approvalRequired;
  final String message;
  final int subjectsImported;
  final int unitsImported;
  final int topicsImported;
  final int documentsImported;
  final int relationshipsImported;

  const ManifestImportResult({
    required this.applied,
    this.approvalRequired = false,
    required this.message,
    this.subjectsImported = 0,
    this.unitsImported = 0,
    this.topicsImported = 0,
    this.documentsImported = 0,
    this.relationshipsImported = 0,
  });
}
