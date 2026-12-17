import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/database_provider.dart';
import '../database/document_repository.dart';
import '../filesystem/filesystem_service.dart';
import 'metadata_models.dart';

class MetadataRepository {
  final Database _db;
  final Uuid _uuid = const Uuid();

  MetadataRepository(this._db);

  Database get database => _db;

  // ---------------------------------------------------------------------------
  // Subjects, Units, Topics & Subtopics
  // ---------------------------------------------------------------------------

  Future<StudySubject> findOrCreateSubject({
    required String name,
    String? description,
    String? colorHex,
  }) async {
    final trimmed = name.trim();
    final existing = await _db.query(
      'subjects',
      where: 'LOWER(name) = LOWER(?)',
      whereArgs: [trimmed],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      return StudySubject.fromMap(existing.first);
    }
    final now = DateTime.now();
    final subject = StudySubject(
      id: _uuid.v4(),
      name: trimmed,
      description: description,
      colorHex: colorHex,
      createdAt: now,
      updatedAt: now,
    );
    await _db.insert('subjects', subject.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    return subject;
  }

  Future<void> upsertSubject(StudySubject subject) async {
    await _db.insert('subjects', subject.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<StudySubject>> getSubjects() async {
    final rows = await _db.query('subjects', orderBy: 'name ASC');
    return rows.map(StudySubject.fromMap).toList();
  }

  Future<StudyUnit> findOrCreateUnit({
    required String subjectId,
    required String name,
    int orderIndex = 0,
  }) async {
    final trimmed = name.trim();
    final existing = await _db.query(
      'units',
      where: 'subject_id = ? AND LOWER(name) = LOWER(?)',
      whereArgs: [subjectId, trimmed],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      return StudyUnit.fromMap(existing.first);
    }
    final unit = StudyUnit(
      id: _uuid.v4(),
      subjectId: subjectId,
      name: trimmed,
      orderIndex: orderIndex,
      createdAt: DateTime.now(),
    );
    await _db.insert('units', unit.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    return unit;
  }

  Future<void> upsertUnit(StudyUnit unit) async {
    await _db.insert('units', unit.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<StudyUnit>> getUnits({String? subjectId}) async {
    final rows = await _db.query(
      'units',
      where: subjectId == null ? null : 'subject_id = ?',
      whereArgs: subjectId == null ? null : [subjectId],
      orderBy: 'order_index ASC, name ASC',
    );
    return rows.map(StudyUnit.fromMap).toList();
  }

  Future<StudyTopic> findOrCreateTopic({
    required String name,
    String? unitId,
    String? parentTopicId,
    String? summary,
  }) async {
    final trimmed = name.trim();
    final whereClauses = <String>['LOWER(name) = LOWER(?)'];
    final whereArgs = <Object?>[trimmed];

    if (unitId != null) {
      whereClauses.add('unit_id = ?');
      whereArgs.add(unitId);
    } else {
      whereClauses.add('unit_id IS NULL');
    }

    if (parentTopicId != null) {
      whereClauses.add('parent_topic_id = ?');
      whereArgs.add(parentTopicId);
    } else {
      whereClauses.add('parent_topic_id IS NULL');
    }

    final existing = await _db.query(
      'topics',
      where: whereClauses.join(' AND '),
      whereArgs: whereArgs,
      limit: 1,
    );
    if (existing.isNotEmpty) {
      return StudyTopic.fromMap(existing.first);
    }
    final topic = StudyTopic(
      id: _uuid.v4(),
      unitId: unitId,
      parentTopicId: parentTopicId,
      name: trimmed,
      summary: summary,
      createdAt: DateTime.now(),
    );
    await _db.insert('topics', topic.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    return topic;
  }

  Future<void> upsertTopic(StudyTopic topic) async {
    await _db.insert('topics', topic.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<StudyTopic>> getTopics({String? unitId, String? parentTopicId}) async {
    final clauses = <String>[];
    final args = <Object?>[];
    if (unitId != null) {
      clauses.add('unit_id = ?');
      args.add(unitId);
    }
    if (parentTopicId != null) {
      clauses.add('parent_topic_id = ?');
      args.add(parentTopicId);
    }
    final rows = await _db.query(
      'topics',
      where: clauses.isEmpty ? null : clauses.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'name ASC',
    );
    return rows.map(StudyTopic.fromMap).toList();
  }

  // ---------------------------------------------------------------------------
  // Document <-> Topic Associations & User Corrections
  // ---------------------------------------------------------------------------

  Future<DocumentTopicLink> linkDocumentToTopic({
    required String documentId,
    required String topicId,
    double confidence = 1.0,
    bool isUserConfirmed = false,
    String source = 'auto',
  }) async {
    final existing = await _db.query(
      'document_topics',
      where: 'document_id = ? AND topic_id = ?',
      whereArgs: [documentId, topicId],
      limit: 1,
    );
    final link = DocumentTopicLink(
      id: existing.isNotEmpty ? (existing.first['id'] as String) : _uuid.v4(),
      documentId: documentId,
      topicId: topicId,
      confidence: confidence.clamp(0.0, 1.0),
      isUserConfirmed: isUserConfirmed,
      source: source,
      createdAt: existing.isNotEmpty
          ? DateTime.fromMillisecondsSinceEpoch(existing.first['created_at'] as int)
          : DateTime.now(),
    );
    await _db.insert(
      'document_topics',
      link.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _touchDocumentUpdatedAt(documentId);
    return link;
  }

  Future<void> unlinkDocumentFromTopic(String documentId, String topicId) async {
    await _db.delete(
      'document_topics',
      where: 'document_id = ? AND topic_id = ?',
      whereArgs: [documentId, topicId],
    );
    await _touchDocumentUpdatedAt(documentId);
  }

  Future<List<DocumentTopicLink>> getLinksForDocument(String documentId) async {
    final rows = await _db.query(
      'document_topics',
      where: 'document_id = ?',
      whereArgs: [documentId],
      orderBy: 'confidence DESC',
    );
    return rows.map(DocumentTopicLink.fromMap).toList();
  }

  Future<List<Document>> getDocumentsForTopic(String topicId) async {
    final rows = await _db.rawQuery('''
      SELECT d.*
      FROM documents d
      INNER JOIN document_topics dt ON dt.document_id = d.id
      WHERE dt.topic_id = ?
      ORDER BY dt.confidence DESC, d.added_at DESC
    ''', [topicId]);
    return rows.map(Document.fromMap).toList();
  }

  Future<List<DocumentTopicLink>> getAllDocumentTopicLinks() async {
    final rows = await _db.query('document_topics');
    return rows.map(DocumentTopicLink.fromMap).toList();
  }

  /// Replaces a document's topic associations with user-confirmed selections
  /// and updates the latest classification result status to 'confirmed'.
  Future<void> confirmOrCorrectDocumentTopics({
    required String documentId,
    required List<String> topicIds,
  }) async {
    await _db.transaction((txn) async {
      await txn.delete(
        'document_topics',
        where: 'document_id = ?',
        whereArgs: [documentId],
      );
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      for (final topicId in topicIds.toSet()) {
        await txn.insert(
          'document_topics',
          {
            'id': _uuid.v4(),
            'document_id': documentId,
            'topic_id': topicId,
            'confidence': 1.0,
            'is_user_confirmed': 1,
            'source': 'user',
            'created_at': nowMs,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await txn.update(
        'classification_results',
        {'status': 'confirmed', 'confidence': 1.0},
        where: 'document_id = ?',
        whereArgs: [documentId],
      );
      await txn.update(
        'documents',
        {'updated_at': nowMs},
        where: 'id = ?',
        whereArgs: [documentId],
      );
    });
  }

  // ---------------------------------------------------------------------------
  // Classification Results & Heuristic Discovery
  // ---------------------------------------------------------------------------

  Future<void> saveClassificationResult(ClassificationResultRecord result) async {
    await _db.insert(
      'classification_results',
      result.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<ClassificationResultRecord?> getLatestClassification(String documentId) async {
    final rows = await _db.query(
      'classification_results',
      where: 'document_id = ?',
      whereArgs: [documentId],
      orderBy: 'created_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ClassificationResultRecord.fromMap(rows.first);
  }

  Future<List<ClassificationResultRecord>> getAllLatestClassifications() async {
    final rows = await _db.query('classification_results', orderBy: 'created_at DESC');
    final seen = <String>{};
    final out = <ClassificationResultRecord>[];
    for (final row in rows) {
      final docId = row['document_id'] as String;
      if (seen.add(docId)) {
        out.add(ClassificationResultRecord.fromMap(row));
      }
    }
    return out;
  }

  /// Derives initial subject/unit/topic candidates from folder hierarchy and filename tokens.
  /// Heuristic confidence is capped conservatively below user-confirmed thresholds so
  /// uncertain items remain flagged as pending review.
  Future<ClassificationResultRecord> autoDiscoverMetadataForDocument(
    Document document, {
    String? folderNameHint,
    String? contentSample,
  }) async {
    final tokens = <String>{
      ..._tokenize(document.title),
      if (folderNameHint != null) ..._tokenize(folderNameHint),
      if (contentSample != null) ..._tokenize(contentSample).take(12),
    }.toList();

    final subjectName = folderNameHint != null && folderNameHint.trim().isNotEmpty
        ? folderNameHint.trim()
        : 'General Study';

    final subject = await findOrCreateSubject(name: subjectName);
    final unit = await findOrCreateUnit(subjectId: subject.id, name: 'Core Unit');

    final topicTitle = _cleanTopicName(p.basenameWithoutExtension(document.title));
    final topic = await findOrCreateTopic(
      name: topicTitle,
      unitId: unit.id,
      summary: tokens.isEmpty ? null : 'Keywords: ${tokens.take(6).join(', ')}',
    );

    final confidence = contentSample != null && contentSample.trim().length > 40 ? 0.65 : 0.45;
    await linkDocumentToTopic(
      documentId: document.id,
      topicId: topic.id,
      confidence: confidence,
      isUserConfirmed: false,
      source: 'auto',
    );

    final record = ClassificationResultRecord(
      id: _uuid.v4(),
      documentId: document.id,
      predictedSubject: subject.name,
      predictedUnit: unit.name,
      predictedTopics: [topic.name],
      keywords: tokens.take(8).toList(),
      docType: document.fileType ?? p.extension(document.title).replaceFirst('.', '').toLowerCase(),
      confidence: confidence,
      status: confidence >= 0.8 ? 'auto_accepted' : 'pending_review',
      createdAt: DateTime.now(),
    );
    await saveClassificationResult(record);
    return record;
  }

  // ---------------------------------------------------------------------------
  // Document Hashing, Duplicate Detection, Versioning & Permissions
  // ---------------------------------------------------------------------------

  Future<void> updateDocumentMetadataFields({
    required String documentId,
    String? fileType,
    String? contentHash,
    String? relativePath,
    int? pageCount,
    String? extractionStatus,
    String? indexingStatus,
  }) async {
    final values = <String, Object?>{
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    };
    if (fileType != null) values['file_type'] = fileType;
    if (contentHash != null) values['content_hash'] = contentHash;
    if (relativePath != null) values['relative_path'] = relativePath;
    if (pageCount != null) values['page_count'] = pageCount;
    if (extractionStatus != null) values['extraction_status'] = extractionStatus;
    if (indexingStatus != null) values['indexing_status'] = indexingStatus;

    await _db.update('documents', values, where: 'id = ?', whereArgs: [documentId]);
  }

  Future<List<Document>> findDocumentsByContentHash(String contentHash) async {
    if (contentHash.trim().isEmpty) return const [];
    final rows = await _db.query(
      'documents',
      where: 'content_hash = ?',
      whereArgs: [contentHash],
      orderBy: 'added_at ASC',
    );
    return rows.map(Document.fromMap).toList();
  }

  Future<List<DuplicateDocumentGroup>> detectDuplicates() async {
    final rows = await _db.rawQuery('''
      SELECT * FROM documents
      WHERE content_hash IS NOT NULL AND content_hash != ''
      ORDER BY added_at ASC
    ''');
    final grouped = <String, List<Document>>{};
    for (final row in rows) {
      final doc = Document.fromMap(row);
      final hash = doc.contentHash;
      if (hash == null || hash.isEmpty) continue;
      grouped.putIfAbsent(hash, () => []).add(doc);
    }
    return grouped.entries
        .where((e) => e.value.length > 1)
        .map((e) => DuplicateDocumentGroup(contentHash: e.key, documents: e.value))
        .toList();
  }

  Future<DocumentVersionRecord> recordDocumentVersion({
    required String documentId,
    required String contentHash,
    required String relativePath,
  }) async {
    final existing = await getDocumentVersions(documentId);
    if (existing.isNotEmpty && existing.first.contentHash == contentHash) {
      return existing.first;
    }
    final nextVersion = existing.isEmpty ? 1 : existing.first.versionNumber + 1;
    final record = DocumentVersionRecord(
      id: _uuid.v4(),
      documentId: documentId,
      versionNumber: nextVersion,
      contentHash: contentHash,
      relativePath: relativePath,
      createdAt: DateTime.now(),
    );
    await _db.insert('document_versions', record.toMap());
    return record;
  }

  Future<List<DocumentVersionRecord>> getDocumentVersions(String documentId) async {
    final rows = await _db.query(
      'document_versions',
      where: 'document_id = ?',
      whereArgs: [documentId],
      orderBy: 'version_number DESC',
    );
    return rows.map(DocumentVersionRecord.fromMap).toList();
  }

  Future<DocumentPermissionRecord> getDocumentPermissions(String documentId) async {
    final rows = await _db.query(
      'document_permissions',
      where: 'document_id = ?',
      whereArgs: [documentId],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      return DocumentPermissionRecord.fromMap(rows.first);
    }
    return DocumentPermissionRecord(
      id: 'default-$documentId',
      documentId: documentId,
      allowLocalAi: true,
      allowCloudAi: false,
      updatedAt: DateTime.now(),
    );
  }

  Future<void> setDocumentPermissions({
    required String documentId,
    required bool allowLocalAi,
    required bool allowCloudAi,
  }) async {
    final existing = await _db.query(
      'document_permissions',
      where: 'document_id = ?',
      whereArgs: [documentId],
      limit: 1,
    );
    final record = DocumentPermissionRecord(
      id: existing.isNotEmpty ? (existing.first['id'] as String) : _uuid.v4(),
      documentId: documentId,
      allowLocalAi: allowLocalAi,
      allowCloudAi: allowCloudAi,
      updatedAt: DateTime.now(),
    );
    await _db.insert(
      'document_permissions',
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<DocumentPermissionRecord>> getAllPermissions() async {
    final rows = await _db.query('document_permissions');
    return rows.map(DocumentPermissionRecord.fromMap).toList();
  }

  // ---------------------------------------------------------------------------
  // Knowledge Relationships
  // ---------------------------------------------------------------------------

  Future<KnowledgeRelationshipRecord> upsertKnowledgeRelationship({
    required String sourceTopicId,
    required String targetTopicId,
    required String relationshipType,
    double weight = 1.0,
    String? explicitId,
    DateTime? createdAt,
  }) async {
    if (!kKnowledgeRelationshipTypes.contains(relationshipType)) {
      throw ArgumentError.value(
        relationshipType,
        'relationshipType',
        'Unsupported relationship type. Allowed: $kKnowledgeRelationshipTypes',
      );
    }
    final existing = await _db.query(
      'knowledge_relationships',
      where: 'source_topic_id = ? AND target_topic_id = ? AND relationship_type = ?',
      whereArgs: [sourceTopicId, targetTopicId, relationshipType],
      limit: 1,
    );
    final record = KnowledgeRelationshipRecord(
      id: explicitId ?? (existing.isNotEmpty ? existing.first['id'] as String : _uuid.v4()),
      sourceTopicId: sourceTopicId,
      targetTopicId: targetTopicId,
      relationshipType: relationshipType,
      weight: weight,
      createdAt: createdAt ??
          (existing.isNotEmpty
              ? DateTime.fromMillisecondsSinceEpoch(existing.first['created_at'] as int)
              : DateTime.now()),
    );
    await _db.insert(
      'knowledge_relationships',
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return record;
  }

  Future<List<KnowledgeRelationshipRecord>> getRelationshipsForTopic(String topicId) async {
    final rows = await _db.query(
      'knowledge_relationships',
      where: 'source_topic_id = ? OR target_topic_id = ?',
      whereArgs: [topicId, topicId],
      orderBy: 'weight DESC',
    );
    return rows.map(KnowledgeRelationshipRecord.fromMap).toList();
  }

  Future<List<KnowledgeRelationshipRecord>> getAllRelationships() async {
    final rows = await _db.query('knowledge_relationships', orderBy: 'created_at ASC');
    return rows.map(KnowledgeRelationshipRecord.fromMap).toList();
  }

  // ---------------------------------------------------------------------------
  // Metadata Inspection, Search & Stale Detection
  // ---------------------------------------------------------------------------

  Future<DocumentMetadataBundle?> getDocumentMetadataBundle(String documentId) async {
    final docRows = await _db.query('documents', where: 'id = ?', whereArgs: [documentId], limit: 1);
    if (docRows.isEmpty) return null;
    final doc = Document.fromMap(docRows.first);

    String? folderName;
    if (doc.folderId != null) {
      final fRows = await _db.query('folders', where: 'id = ?', whereArgs: [doc.folderId], limit: 1);
      if (fRows.isNotEmpty) {
        folderName = fRows.first['name'] as String?;
      }
    }

    final links = await getLinksForDocument(documentId);
    final topicsList = await getTopics();
    final unitsList = await getUnits();
    final subjectsList = await getSubjects();

    final topicById = {for (final t in topicsList) t.id: t};
    final unitById = {for (final u in unitsList) u.id: u};
    final subjectById = {for (final s in subjectsList) s.id: s};

    final resolvedTopics = <ResolvedTopicContext>[];
    final relatedEdges = <KnowledgeRelationshipRecord>[];
    final seenEdgeIds = <String>{};

    for (final link in links) {
      final topic = topicById[link.topicId];
      if (topic == null) continue;
      final unit = topic.unitId != null ? unitById[topic.unitId] : null;
      final subject = unit != null ? subjectById[unit.subjectId] : null;
      resolvedTopics.add(
        ResolvedTopicContext(topic: topic, unit: unit, subject: subject, link: link),
      );
      final edges = await getRelationshipsForTopic(topic.id);
      for (final edge in edges) {
        if (seenEdgeIds.add(edge.id)) {
          relatedEdges.add(edge);
        }
      }
    }

    return DocumentMetadataBundle(
      document: doc,
      folderName: folderName,
      topics: resolvedTopics,
      latestClassification: await getLatestClassification(documentId),
      permissions: await getDocumentPermissions(documentId),
      versions: await getDocumentVersions(documentId),
      relatedTopicEdges: relatedEdges,
    );
  }

  Future<List<DocumentMetadataBundle>> searchMetadata(String query) async {
    final trimmed = query.trim().toLowerCase();
    final docRows = await _db.query('documents', orderBy: 'added_at DESC');
    final results = <DocumentMetadataBundle>[];

    for (final row in docRows) {
      final doc = Document.fromMap(row);
      final bundle = await getDocumentMetadataBundle(doc.id);
      if (bundle == null) continue;

      if (trimmed.isEmpty) {
        results.add(bundle);
        continue;
      }

      final matchesTitle = doc.title.toLowerCase().contains(trimmed);
      final matchesFolder = bundle.folderName?.toLowerCase().contains(trimmed) ?? false;
      final matchesTopic = bundle.topics.any(
        (t) =>
            t.topic.name.toLowerCase().contains(trimmed) ||
            (t.unit?.name.toLowerCase().contains(trimmed) ?? false) ||
            (t.subject?.name.toLowerCase().contains(trimmed) ?? false),
      );
      final matchesKeywords = bundle.latestClassification?.keywords
              .any((k) => k.toLowerCase().contains(trimmed)) ??
          false;

      if (matchesTitle || matchesFolder || matchesTopic || matchesKeywords) {
        results.add(bundle);
      }
    }

    return results;
  }

  /// Returns metadata summaries strictly filtered by AI permission (local vs cloud).
  Future<List<Map<String, dynamic>>> getAuthorizedMetadataSummaries({
    bool forCloudAi = false,
  }) async {
    final docRows = await _db.query('documents', orderBy: 'added_at DESC');
    final out = <Map<String, dynamic>>[];

    for (final row in docRows) {
      final id = row['id'] as String;
      final bundle = await getDocumentMetadataBundle(id);
      if (bundle == null) continue;
      if (forCloudAi && !bundle.permissions.allowCloudAi) continue;
      if (!forCloudAi && !bundle.permissions.allowLocalAi) continue;
      out.add(bundle.toAiSafeMap());
    }
    return out;
  }

  /// Scans stored document records against disk state to flag missing files,
  /// hash mismatches, missing hashes, or unsafe path references.
  Future<List<StaleDocumentFinding>> findStaleDocuments({String? baseDirOverride}) async {
    final docRows = await _db.query('documents', orderBy: 'added_at DESC');
    final findings = <StaleDocumentFinding>[];

    for (final row in docRows) {
      final doc = Document.fromMap(row);
      final relPath = doc.relativePath;
      if (relPath != null && relPath.isNotEmpty && !FilesystemService.isSafeRelativePath(relPath)) {
        findings.add(
          StaleDocumentFinding(
            documentId: doc.id,
            title: doc.title,
            reason: 'relative_path_invalid',
            storedHash: doc.contentHash,
          ),
        );
        continue;
      }

      String? candidatePath = doc.filePath;
      if ((candidatePath.isEmpty || candidatePath.startsWith('Imported_Files')) && relPath != null) {
        candidatePath = FilesystemService.resolveRelativePath(
          relPath,
          baseDirOverride: baseDirOverride,
        );
      }

      if (candidatePath == null || candidatePath.isEmpty) {
        findings.add(
          StaleDocumentFinding(
            documentId: doc.id,
            title: doc.title,
            reason: 'missing_file',
            storedHash: doc.contentHash,
          ),
        );
        continue;
      }

      final diskHash = await FilesystemService.computeFileSha256(candidatePath);
      if (diskHash == null) {
        findings.add(
          StaleDocumentFinding(
            documentId: doc.id,
            title: doc.title,
            reason: 'missing_file',
            storedHash: doc.contentHash,
          ),
        );
      } else if (doc.contentHash == null || doc.contentHash!.isEmpty) {
        findings.add(
          StaleDocumentFinding(
            documentId: doc.id,
            title: doc.title,
            reason: 'missing_hash',
            diskHash: diskHash,
          ),
        );
      } else if (doc.contentHash != diskHash) {
        findings.add(
          StaleDocumentFinding(
            documentId: doc.id,
            title: doc.title,
            reason: 'hash_mismatch',
            storedHash: doc.contentHash,
            diskHash: diskHash,
          ),
        );
      }
    }

    return findings;
  }

  Future<void> _touchDocumentUpdatedAt(String documentId) async {
    await _db.update(
      'documents',
      {'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [documentId],
    );
  }

  static List<String> _tokenize(String input) {
    final normalized = input.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]+'), ' ');
    return normalized
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 3)
        .toList();
  }

  static String _cleanTopicName(String rawTitle) {
    final cleaned = rawTitle
        .replaceAll(RegExp(r'^[0-9a-f]{8}_', caseSensitive: false), '')
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .trim();
    if (cleaned.isEmpty) return 'General Topic';
    return cleaned.length > 64 ? cleaned.substring(0, 64).trim() : cleaned;
  }
}

final metadataRepositoryProvider = FutureProvider<MetadataRepository>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  return MetadataRepository(db);
});
