import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/database_provider.dart';
import '../database/document_repository.dart';
import '../filesystem/filesystem_service.dart';
import '../metadata/metadata_models.dart';
import '../metadata/metadata_repository.dart';
import '../metadata/metadata_service.dart';
import 'content_chunker.dart';
import 'content_classifier.dart';
import 'format_extractors.dart';
import 'ingestion_models.dart';
import 'ocr_engine.dart';

class DocumentIngestionService {
  final Database _db;
  final DocumentRepository _docRepo;
  final MetadataRepository _metaRepo;
  final MetadataService _metadataService;
  final ContentChunker _chunker;
  final ContentClassifier _classifier;
  final Uuid _uuid = const Uuid();

  DocumentIngestionService({
    required Database db,
    required DocumentRepository docRepo,
    required MetadataRepository metaRepo,
    required MetadataService metadataService,
    ContentChunker chunker = const ContentChunker(),
    ContentClassifier? classifier,
  })  : _db = db,
        _docRepo = docRepo,
        _metaRepo = metaRepo,
        _metadataService = metadataService,
        _chunker = chunker,
        _classifier = classifier ?? ContentClassifier();

  Future<DocumentValidationResult> validateDocumentFile(String filePath) {
    return DocumentValidators.validateFile(filePath);
  }

  Future<List<Document>> findDuplicatesByHash(String filePath) async {
    final hash = await FilesystemService.computeFileSha256(filePath);
    if (hash == null || hash.isEmpty) return const [];
    return _metaRepo.findDocumentsByContentHash(hash);
  }

  /// Runs the end-to-end batched ingestion pipeline for [document]:
  /// validate -> hash -> extract in batches -> chunk -> index into SQLite FTS5 ->
  /// classify by content -> update metadata & manifest -> persist job checkpoint.
  Future<IngestionOutcome> ingestDocument(
    Document document, {
    int batchSize = 5,
    String? folderNameHint,
    bool syncManifest = true,
    OcrEngine? ocrEngineOverride,
  }) async {
    final jobId = _uuid.v4();
    final now = DateTime.now();

    final validation = await DocumentValidators.validateFile(document.filePath);
    if (!validation.isValid) {
      await _upsertJob(
        IngestionJobRecord(
          id: jobId,
          documentId: document.id,
          jobType: 'full_ingestion',
          state: 'failed',
          progress: 0.0,
          attempts: 1,
          lastError: validation.error,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await _metaRepo.updateDocumentMetadataFields(
        documentId: document.id,
        extractionStatus: 'failed',
        indexingStatus: 'failed',
      );
      return IngestionOutcome(
        documentId: document.id,
        jobId: jobId,
        success: false,
        error: validation.error,
      );
    }

    await _upsertJob(
      IngestionJobRecord(
        id: jobId,
        documentId: document.id,
        jobType: 'full_ingestion',
        state: 'extracting',
        progress: 0.05,
        attempts: 1,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final contentHash = await FilesystemService.computeFileSha256(document.filePath);
    final relativePath = FilesystemService.toRelativePath(document.filePath);

    await _metaRepo.updateDocumentMetadataFields(
      documentId: document.id,
      fileType: validation.extension,
      contentHash: contentHash,
      relativePath: relativePath,
      extractionStatus: 'in_progress',
      indexingStatus: 'in_progress',
    );

    if (contentHash != null && contentHash.isNotEmpty) {
      await _metaRepo.recordDocumentVersion(
        documentId: document.id,
        contentHash: contentHash,
        relativePath: relativePath,
      );
    }

    await _metaRepo.setDocumentPermissions(
      documentId: document.id,
      allowLocalAi: true,
      allowCloudAi: (await _metaRepo.getDocumentPermissions(document.id)).allowCloudAi,
    );

    // Clear previous chunks before fresh batched indexing.
    await _clearChunksForDocument(document.id);

    final extractor = DocumentExtractor(ocrEngine: ocrEngineOverride);
    final collectedHeadings = <String>{};
    final classificationSamples = <String>[];
    bool hasFormulas = false;
    int totalChunksCreated = 0;
    int nextChunkIndex = 0;

    try {
      final summary = await extractor.extractInBatches(
        filePath: document.filePath,
        fileType: validation.extension,
        batchSize: batchSize,
        onBatch: (segments, processedPages, totalPagesHint) async {
          final batchChunks = <DocumentChunkRecord>[];
          for (final seg in segments) {
            if (seg.heading != null && seg.heading!.trim().isNotEmpty) {
              collectedHeadings.add(seg.heading!.trim());
            }
            if (seg.formulas.isNotEmpty) {
              hasFormulas = true;
            }
            if (classificationSamples.length < 12 && seg.text.trim().isNotEmpty) {
              classificationSamples.add(
                seg.text.length > 1200 ? seg.text.substring(0, 1200) : seg.text,
              );
            }
            final segChunks = _chunker.chunkSegment(
              documentId: document.id,
              segment: seg,
              startingChunkIndex: nextChunkIndex,
            );
            nextChunkIndex += segChunks.length;
            batchChunks.addAll(segChunks);
          }

          await _persistChunkBatch(
            documentId: document.id,
            documentTitle: document.title,
            chunks: batchChunks,
          );
          totalChunksCreated += batchChunks.length;

          final ratio = totalPagesHint != null && totalPagesHint > 0
              ? (processedPages / totalPagesHint).clamp(0.0, 1.0)
              : 0.5;
          await _upsertJob(
            IngestionJobRecord(
              id: jobId,
              documentId: document.id,
              jobType: 'full_ingestion',
              state: 'indexing',
              progress: 0.1 + ratio * 0.7,
              attempts: 1,
              checkpointJson: jsonEncode({
                'processed_pages': processedPages,
                'chunks_indexed': totalChunksCreated,
              }),
              createdAt: now,
              updatedAt: DateTime.now(),
            ),
          );
        },
      );

      // Content-based classification
      final analysis = _classifier.classify(
        documentTitle: document.title,
        fileType: validation.extension,
        headings: collectedHeadings.toList(),
        sampleTexts: classificationSamples,
        folderNameHint: folderNameHint,
        hasFormulas: hasFormulas,
      );

      final subject = await _metaRepo.findOrCreateSubject(name: analysis.predictedSubject);
      final unit = await _metaRepo.findOrCreateUnit(
        subjectId: subject.id,
        name: analysis.predictedUnit,
      );

      // Link multiple topics without clobbering user-confirmed topics.
      final existingLinks = await _metaRepo.getLinksForDocument(document.id);
      final userConfirmedTopicIds =
          existingLinks.where((l) => l.isUserConfirmed).map((l) => l.topicId).toSet();

      for (final topicName in analysis.predictedTopics) {
        final topic = await _metaRepo.findOrCreateTopic(
          name: topicName,
          unitId: unit.id,
          summary: analysis.keywords.isEmpty ? null : 'Keywords: ${analysis.keywords.join(', ')}',
        );
        if (!userConfirmedTopicIds.contains(topic.id)) {
          await _metaRepo.linkDocumentToTopic(
            documentId: document.id,
            topicId: topic.id,
            confidence: analysis.confidence,
            isUserConfirmed: false,
            source: 'content_classifier',
          );
        }
      }

      await _metaRepo.saveClassificationResult(
        ClassificationResultRecord(
          id: _uuid.v4(),
          documentId: document.id,
          predictedSubject: analysis.predictedSubject,
          predictedUnit: analysis.predictedUnit,
          predictedTopics: analysis.predictedTopics,
          keywords: analysis.keywords,
          docType: analysis.docType,
          confidence: analysis.confidence,
          status: analysis.needsUserConfirmation ? 'pending_review' : 'auto_classified',
          createdAt: DateTime.now(),
        ),
      );

      final extractionStatus = summary.warnings.isNotEmpty && totalChunksCreated == 0
          ? 'partial'
          : 'completed';
      final indexingStatus = totalChunksCreated > 0 ? 'indexed' : 'empty';

      await _metaRepo.updateDocumentMetadataFields(
        documentId: document.id,
        fileType: validation.extension,
        contentHash: contentHash,
        relativePath: relativePath,
        pageCount: summary.totalPages,
        extractionStatus: extractionStatus,
        indexingStatus: indexingStatus,
      );

      final finalState = analysis.needsUserConfirmation ? 'needs_review' : 'completed';
      await _upsertJob(
        IngestionJobRecord(
          id: jobId,
          documentId: document.id,
          jobType: 'full_ingestion',
          state: finalState,
          progress: 1.0,
          attempts: 1,
          checkpointJson: jsonEncode({
            'total_pages': summary.totalPages,
            'chunks_indexed': totalChunksCreated,
            'warnings': summary.warnings,
          }),
          createdAt: now,
          updatedAt: DateTime.now(),
        ),
      );

      if (syncManifest) {
        await _metadataService.exportManifestSnapshot();
      }

      return IngestionOutcome(
        documentId: document.id,
        jobId: jobId,
        success: true,
        pagesProcessed: summary.totalPages,
        chunksCreated: totalChunksCreated,
        usedOcr: summary.usedOcr,
        requiresReview: analysis.needsUserConfirmation,
        classification: analysis,
        warnings: summary.warnings,
      );
    } catch (e) {
      await _metaRepo.updateDocumentMetadataFields(
        documentId: document.id,
        extractionStatus: 'failed',
        indexingStatus: 'failed',
      );
      await _upsertJob(
        IngestionJobRecord(
          id: jobId,
          documentId: document.id,
          jobType: 'full_ingestion',
          state: 'failed',
          progress: 0.0,
          attempts: 1,
          lastError: e.toString(),
          createdAt: now,
          updatedAt: DateTime.now(),
        ),
      );
      return IngestionOutcome(
        documentId: document.id,
        jobId: jobId,
        success: false,
        error: e.toString(),
      );
    }
  }

  /// Searches indexed page-aware chunks completely offline using SQLite FTS5
  /// (with parameterized LIKE fallback) and returns verified page citations.
  Future<List<OfflineSearchHit>> searchOffline(
    String query, {
    String? documentId,
    String? topicId,
    int limit = 20,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    // Try FTS5 first when safe alphanumeric tokens exist.
    final safeFtsTerms = trimmed
        .replaceAll(RegExp(r'[^a-zA-Z0-9\s]+'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    if (safeFtsTerms.isNotEmpty) {
      try {
        final ftsQuery = safeFtsTerms.map((t) => '"$t"*').join(' ');
        final args = <Object?>[ftsQuery];
        final whereExtra = <String>[];
        if (documentId != null) {
          whereExtra.add('dc.document_id = ?');
          args.add(documentId);
        }
        if (topicId != null) {
          whereExtra.add(
            'EXISTS (SELECT 1 FROM document_topics dt WHERE dt.document_id = dc.document_id AND dt.topic_id = ?)',
          );
          args.add(topicId);
        }
        args.add(limit);

        final extraSql = whereExtra.isEmpty ? '' : 'AND ${whereExtra.join(' AND ')}';
        final rows = await _db.rawQuery('''
          SELECT dc.id AS chunk_id,
                 dc.document_id,
                 d.title AS document_title,
                 dc.page_number,
                 dc.heading,
                 dc.content
          FROM document_index di
          INNER JOIN document_chunks dc ON dc.id = di.chunk_id
          INNER JOIN documents d ON d.id = dc.document_id
          WHERE document_index MATCH ? $extraSql
          LIMIT ?
        ''', args);

        if (rows.isNotEmpty) {
          return rows.map((row) {
            final content = row['content'] as String;
            return OfflineSearchHit(
              chunkId: row['chunk_id'] as String,
              documentId: row['document_id'] as String,
              documentTitle: row['document_title'] as String,
              pageNumber: (row['page_number'] as int?) ?? 1,
              heading: row['heading'] as String?,
              snippet: content.length > 220 ? '${content.substring(0, 220)}...' : content,
            );
          }).toList();
        }
      } catch (e) {
        debugPrint('FTS5 search fallback to LIKE: $e');
      }
    }

    // Parameterized LIKE fallback
    final likeArg = '%${trimmed.toLowerCase()}%';
    final args = <Object?>[likeArg, likeArg, likeArg];
    final extra = <String>[];
    if (documentId != null) {
      extra.add('dc.document_id = ?');
      args.add(documentId);
    }
    if (topicId != null) {
      extra.add(
        'EXISTS (SELECT 1 FROM document_topics dt WHERE dt.document_id = dc.document_id AND dt.topic_id = ?)',
      );
      args.add(topicId);
    }
    args.add(limit);
    final extraSql = extra.isEmpty ? '' : 'AND ${extra.join(' AND ')}';

    final rows = await _db.rawQuery('''
      SELECT dc.id AS chunk_id,
             dc.document_id,
             d.title AS document_title,
             dc.page_number,
             dc.heading,
             dc.content
      FROM document_chunks dc
      INNER JOIN documents d ON d.id = dc.document_id
      WHERE (LOWER(dc.content) LIKE ? OR LOWER(COALESCE(dc.heading, '')) LIKE ? OR LOWER(d.title) LIKE ?)
        $extraSql
      ORDER BY dc.page_number ASC, dc.chunk_index ASC
      LIMIT ?
    ''', args);

    return rows.map((row) {
      final content = row['content'] as String;
      return OfflineSearchHit(
        chunkId: row['chunk_id'] as String,
        documentId: row['document_id'] as String,
        documentTitle: row['document_title'] as String,
        pageNumber: (row['page_number'] as int?) ?? 1,
        heading: row['heading'] as String?,
        snippet: content.length > 220 ? '${content.substring(0, 220)}...' : content,
        score: 0.7,
      );
    }).toList();
  }

  Future<List<DocumentChunkRecord>> getChunksForDocument(String documentId) async {
    final rows = await _db.query(
      'document_chunks',
      where: 'document_id = ?',
      whereArgs: [documentId],
      orderBy: 'page_number ASC, chunk_index ASC',
    );
    return rows.map(DocumentChunkRecord.fromMap).toList();
  }

  Future<List<IngestionJobRecord>> getAllJobs() async {
    final rows = await _db.query('ingestion_jobs', orderBy: 'updated_at DESC');
    return rows.map(IngestionJobRecord.fromMap).toList();
  }

  Future<IngestionJobRecord?> getLatestJobForDocument(String documentId) async {
    final rows = await _db.query(
      'ingestion_jobs',
      where: 'document_id = ?',
      whereArgs: [documentId],
      orderBy: 'updated_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return IngestionJobRecord.fromMap(rows.first);
  }

  Future<int> reindexAllPending({OcrEngine? ocrEngineOverride}) async {
    final docs = await _docRepo.getAllDocumentsAcrossFolders();
    int count = 0;
    for (final doc in docs) {
      if (doc.indexingStatus == 'pending' || doc.indexingStatus == 'failed') {
        final folder = doc.folderId != null ? await _docRepo.getFolderById(doc.folderId!) : null;
        await ingestDocument(
          doc,
          folderNameHint: folder?.name,
          syncManifest: false,
          ocrEngineOverride: ocrEngineOverride,
        );
        count++;
      }
    }
    if (count > 0) {
      await _metadataService.exportManifestSnapshot();
    }
    return count;
  }

  Future<void> _clearChunksForDocument(String documentId) async {
    await _db.delete('document_chunks', where: 'document_id = ?', whereArgs: [documentId]);
    try {
      await _db.delete('document_index', where: 'document_id = ?', whereArgs: [documentId]);
    } catch (_) {}
  }

  Future<void> _persistChunkBatch({
    required String documentId,
    required String documentTitle,
    required List<DocumentChunkRecord> chunks,
  }) async {
    if (chunks.isEmpty) return;
    await _db.transaction((txn) async {
      for (final chunk in chunks) {
        await txn.insert('document_chunks', chunk.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
        try {
          await txn.insert('document_index', {
            'chunk_id': chunk.id,
            'document_id': documentId,
            'title': p.basename(documentTitle),
            'heading': chunk.heading ?? '',
            'content': chunk.content,
          });
        } catch (e) {
          debugPrint('Skipping FTS5 insert on unsupported SQLite build: $e');
        }
      }
    });
  }

  Future<void> _upsertJob(IngestionJobRecord job) async {
    await _db.insert(
      'ingestion_jobs',
      job.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}

final documentIngestionServiceProvider = FutureProvider<DocumentIngestionService>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  final docRepo = await ref.watch(documentRepositoryProvider.future);
  final metaRepo = await ref.watch(metadataRepositoryProvider.future);
  final metadataService = await ref.watch(metadataServiceProvider.future);
  return DocumentIngestionService(
    db: db,
    docRepo: docRepo,
    metaRepo: metaRepo,
    metadataService: metadataService,
  );
});
