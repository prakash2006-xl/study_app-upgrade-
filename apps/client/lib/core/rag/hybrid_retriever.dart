import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../metadata/metadata_repository.dart';
import 'prompt_injection_guard.dart';
import 'rag_models.dart';

class HybridRetriever {
  final Database _db;
  final MetadataRepository _metaRepo;

  HybridRetriever({
    required Database db,
    required MetadataRepository metaRepo,
  })  : _db = db,
        _metaRepo = metaRepo;

  static const Set<String> _stopWords = {
    'what', 'when', 'where', 'which', 'how', 'why', 'who', 'explain', 'define',
    'compare', 'contrast', 'between', 'summarize', 'summary', 'does', 'mean',
    'the', 'and', 'for', 'with', 'that', 'this', 'from', 'are', 'was', 'were',
    'about', 'into', 'your', 'please', 'tell', 'give', 'notes', 'study',
  };

  /// Analyzes the user's question for intent, keywords, and matching subject/topic IDs.
  Future<QuestionAnalysis> analyzeQuestion(
    String query, {
    String? scopedDocumentId,
  }) async {
    final trimmed = query.trim();
    final lower = trimmed.toLowerCase();

    QueryIntent intent = QueryIntent.generalStudy;
    if (RegExp(r'\b(compare|contrast|difference|differences|versus|vs)\b').hasMatch(lower)) {
      intent = QueryIntent.comparison;
    } else if (RegExp(r'\b(summarize|summary|overview|key points|recap)\b').hasMatch(lower)) {
      intent = QueryIntent.summary;
    } else if (RegExp(r'\b(formula|equation|define|definition|theorem)\b').hasMatch(lower)) {
      intent = QueryIntent.formulaOrDefinition;
    } else if (RegExp(r'\b(step|steps|derive|derivation|solve|calculate|how does)\b').hasMatch(lower)) {
      intent = QueryIntent.stepByStep;
    } else if (lower.endsWith('?') || RegExp(r'^(what|when|where|who|which)\b').hasMatch(lower)) {
      intent = QueryIntent.factual;
    }

    final keywords = _extractKeywords(lower);

    final subjects = await _metaRepo.getSubjects();
    String? subjectId;
    String? subjectName;
    for (final s in subjects) {
      if (lower.contains(s.name.toLowerCase())) {
        subjectId = s.id;
        subjectName = s.name;
        break;
      }
    }

    final topics = await _metaRepo.getTopics();
    final topicIds = <String>[];
    for (final t in topics) {
      if (t.name.length >= 3 && lower.contains(t.name.toLowerCase())) {
        topicIds.add(t.id);
      }
    }

    return QuestionAnalysis(
      originalQuery: trimmed,
      keywords: keywords,
      intent: intent,
      detectedSubjectId: subjectId,
      detectedSubjectName: subjectName,
      detectedTopicIds: topicIds,
      scopedDocumentId: scopedDocumentId,
    );
  }

  /// Stores an optional normalized float32 embedding vector in the SQLite `embeddings` table.
  Future<void> storeChunkEmbedding({
    required String id,
    required String chunkId,
    required String modelId,
    required List<double> vector,
  }) async {
    final f32 = Float32List.fromList(vector);
    await _db.insert(
      'embeddings',
      {
        'id': id,
        'chunk_id': chunkId,
        'model_id': modelId,
        'dimensions': vector.length,
        'vector_blob': f32.buffer.asUint8List(),
        'created_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Performs permission-filtered, metadata-aware hybrid retrieval (FTS5 + LIKE + optional vectors),
  /// suppresses duplicate passages, sanitizes prompt injections, and enforces a token budget.
  Future<BoundedRagContext> retrieveHybrid({
    required QuestionAnalysis analysis,
    String? explicitTopicId,
    List<double>? optionalQueryEmbedding,
    String? embeddingModelId,
    bool forCloudAi = false,
    double relevanceThreshold = 0.12,
    int candidateLimit = 40,
    int maxContextTokens = 1200,
  }) async {
    final lowQualityDocs = await _findLowQualityDocs(
      scopedDocumentId: analysis.scopedDocumentId,
      forCloudAi: forCloudAi,
    );

    final permissionSql = forCloudAi
        ? 'COALESCE(dp.allow_cloud_ai, 0) = 1'
        : 'COALESCE(dp.allow_local_ai, 1) = 1';

    final candidateRows = <Map<String, dynamic>>{};
    final seenChunkIds = <String>{};

    void addRows(List<Map<String, dynamic>> rows) {
      for (final row in rows) {
        final id = row['id'] as String;
        if (seenChunkIds.add(id)) {
          candidateRows.add(row);
        }
      }
    }

    // 1. SQLite FTS5 keyword retrieval
    if (analysis.keywords.isNotEmpty) {
      try {
        final ftsQuery = analysis.keywords.take(8).map((k) => '"$k"*').join(' OR ');
        final args = <Object?>[ftsQuery];
        final extraFilters = <String>[permissionSql];
        if (analysis.scopedDocumentId != null) {
          extraFilters.add('dc.document_id = ?');
          args.add(analysis.scopedDocumentId);
        }
        final targetTopic = explicitTopicId ??
            (analysis.detectedTopicIds.isNotEmpty ? analysis.detectedTopicIds.first : null);
        if (targetTopic != null) {
          extraFilters.add(
            'EXISTS (SELECT 1 FROM document_topics dt WHERE dt.document_id = dc.document_id AND dt.topic_id = ?)',
          );
          args.add(targetTopic);
        }
        args.add(candidateLimit);

        final ftsRows = await _db.rawQuery('''
          SELECT dc.id, dc.document_id, dc.page_number, dc.chunk_index, dc.heading, dc.content,
                 d.title AS document_title, d.extraction_status
          FROM document_index di
          INNER JOIN document_chunks dc ON dc.id = di.chunk_id
          INNER JOIN documents d ON d.id = dc.document_id
          LEFT JOIN document_permissions dp ON dp.document_id = d.id
          WHERE document_index MATCH ? AND ${extraFilters.join(' AND ')}
          LIMIT ?
        ''', args);
        addRows(ftsRows);
      } catch (e) {
        debugPrint('FTS5 query fell back cleanly to LIKE scan: $e');
      }
    }

    // 2. Fallback / supplement via parameterized SQL LIKE and scoped/topic scan
    if (candidateRows.length < candidateLimit) {
      final filters = <String>[permissionSql];
      final args = <Object?>[];

      if (analysis.scopedDocumentId != null) {
        filters.add('dc.document_id = ?');
        args.add(analysis.scopedDocumentId);
      }
      if (explicitTopicId != null) {
        filters.add(
          'EXISTS (SELECT 1 FROM document_topics dt WHERE dt.document_id = dc.document_id AND dt.topic_id = ?)',
        );
        args.add(explicitTopicId);
      }

      if (analysis.keywords.isNotEmpty) {
        final likeClauses = <String>[];
        for (final kw in analysis.keywords.take(6)) {
          likeClauses.add("(LOWER(dc.content) LIKE ? OR LOWER(COALESCE(dc.heading, '')) LIKE ?)");
          args.add('%$kw%');
          args.add('%$kw%');
        }
        filters.add('(${likeClauses.join(' OR ')})');
      }

      args.add(candidateLimit);
      final likeRows = await _db.rawQuery('''
        SELECT dc.id, dc.document_id, dc.page_number, dc.chunk_index, dc.heading, dc.content,
               d.title AS document_title, d.extraction_status
        FROM document_chunks dc
        INNER JOIN documents d ON d.id = dc.document_id
        LEFT JOIN document_permissions dp ON dp.document_id = d.id
        WHERE ${filters.join(' AND ')}
        ORDER BY dc.page_number ASC, dc.chunk_index ASC
        LIMIT ?
      ''', args);
      addRows(likeRows);
    }

    // 3. Also load candidate rows from embeddings if optional vector retrieval requested
    final vectorScoresByChunk = <String, double>{};
    if (optionalQueryEmbedding != null && optionalQueryEmbedding.isNotEmpty) {
      final embArgs = <Object?>[];
      final embFilters = <String>[permissionSql];
      if (embeddingModelId != null) {
        embFilters.add('e.model_id = ?');
        embArgs.add(embeddingModelId);
      }
      if (analysis.scopedDocumentId != null) {
        embFilters.add('dc.document_id = ?');
        embArgs.add(analysis.scopedDocumentId);
      }

      final embRows = await _db.rawQuery('''
        SELECT e.chunk_id, e.vector_blob, e.dimensions,
               dc.id, dc.document_id, dc.page_number, dc.chunk_index, dc.heading, dc.content,
               d.title AS document_title, d.extraction_status
        FROM embeddings e
        INNER JOIN document_chunks dc ON dc.id = e.chunk_id
        INNER JOIN documents d ON d.id = dc.document_id
        LEFT JOIN document_permissions dp ON dp.document_id = d.id
        WHERE ${embFilters.join(' AND ')}
      ''', embArgs);

      addRows(embRows);
      for (final row in embRows) {
        final chunkId = row['chunk_id'] as String;
        final blob = row['vector_blob'] as Uint8List;
        final vec = _decodeFloat32Blob(blob);
        final sim = _cosineSimilarity(optionalQueryEmbedding, vec);
        if (sim > 0) {
          vectorScoresByChunk[chunkId] = sim;
        }
      }
    }

    // 4. Fetch document-topic map to apply metadata/topic boost
    final docTopicLinks = await _metaRepo.getAllDocumentTopicLinks();
    final topicsByDoc = <String, Set<String>>{};
    for (final link in docTopicLinks) {
      topicsByDoc.putIfAbsent(link.documentId, () => <String>{}).add(link.topicId);
    }

    // 5. Score & sanitize candidate passages
    final scored = <RetrievedPassage>[];
    for (final row in candidateRows) {
      final chunkId = row['id'] as String;
      final docId = row['document_id'] as String;
      final docTitle = row['document_title'] as String;
      final pageNum = (row['page_number'] as int?) ?? 1;
      final heading = row['heading'] as String?;
      final rawContent = row['content'] as String;
      final extractionStatus = (row['extraction_status'] as String?) ?? 'completed';

      final kwScore = _scoreKeywordMatch(
        keywords: analysis.keywords,
        content: rawContent,
        heading: heading,
        title: docTitle,
      );
      final semScore = vectorScoresByChunk[chunkId] ?? 0.0;

      double metadataBoost = 0.0;
      final docTopics = topicsByDoc[docId] ?? const <String>{};
      if (explicitTopicId != null && docTopics.contains(explicitTopicId)) {
        metadataBoost += 0.2;
      } else if (analysis.detectedTopicIds.any(docTopics.contains)) {
        metadataBoost += 0.15;
      }

      // If summary intent on explicitly scoped document with no keywords, keep top ordered chunks.
      final summaryBaseline = (analysis.intent == QueryIntent.summary &&
              analysis.scopedDocumentId != null &&
              analysis.keywords.isEmpty)
          ? 0.45
          : 0.0;

      final combined = optionalQueryEmbedding != null && vectorScoresByChunk.isNotEmpty
          ? ((0.55 * kwScore) + (0.45 * semScore) + metadataBoost + summaryBaseline)
              .clamp(0.0, 1.0)
          : (kwScore + metadataBoost + summaryBaseline).clamp(0.0, 1.0);

      if (combined < relevanceThreshold) continue;

      final sanitized = PromptInjectionGuard.sanitizeUntrustedPassage(rawContent);
      scored.add(
        RetrievedPassage(
          chunkId: chunkId,
          documentId: docId,
          documentTitle: docTitle,
          pageNumber: pageNum,
          heading: heading,
          rawContent: rawContent,
          sanitizedContent: sanitized.sanitizedText,
          keywordScore: kwScore,
          semanticScore: semScore,
          combinedScore: combined,
          injectionDetected: sanitized.injectionDetected,
          injectionPatterns: sanitized.matchedPatterns,
          extractionStatus: extractionStatus,
        ),
      );
    }

    scored.sort((a, b) => b.combinedScore.compareTo(a.combinedScore));

    // For comparison intent across multiple docs, interleave top passages per document first.
    final ordered = analysis.intent == QueryIntent.comparison
        ? _diversifyAcrossDocuments(scored)
        : scored;

    // 6. Suppress near-duplicate passages & enforce bounded token budget
    final selected = <RetrievedPassage>[];
    int totalTokens = 0;
    int droppedDuplicates = 0;
    int droppedOverBudget = 0;
    bool injectionWarn = false;

    for (final candidate in ordered) {
      if (_isNearDuplicate(candidate.sanitizedContent, selected)) {
        droppedDuplicates++;
        continue;
      }

      final estTokens = candidate.estimatedTokens;
      if (selected.isNotEmpty && totalTokens + estTokens > maxContextTokens) {
        droppedOverBudget++;
        continue;
      }

      selected.add(candidate);
      totalTokens += estTokens;
      if (candidate.injectionDetected) {
        injectionWarn = true;
      }
    }

    return BoundedRagContext(
      passages: selected,
      totalTokensEstimated: totalTokens,
      droppedDuplicatesCount: droppedDuplicates,
      droppedOverBudgetCount: droppedOverBudget,
      injectionWarningsPresent: injectionWarn,
      lowExtractionQualityDocs: lowQualityDocs,
    );
  }

  Future<List<String>> _findLowQualityDocs({
    String? scopedDocumentId,
    required bool forCloudAi,
  }) async {
    final permSql = forCloudAi
        ? 'COALESCE(dp.allow_cloud_ai, 0) = 1'
        : 'COALESCE(dp.allow_local_ai, 1) = 1';
    final filters = <String>[
      permSql,
      "d.extraction_status IN ('partial', 'failed', 'empty')",
    ];
    final args = <Object?>[];
    if (scopedDocumentId != null) {
      filters.add('d.id = ?');
      args.add(scopedDocumentId);
    }
    final rows = await _db.rawQuery('''
      SELECT d.title, d.extraction_status
      FROM documents d
      LEFT JOIN document_permissions dp ON dp.document_id = d.id
      WHERE ${filters.join(' AND ')}
    ''', args);
    return rows.map((r) => '${r['title']} (${r['extraction_status']})').toList();
  }

  static List<RetrievedPassage> _diversifyAcrossDocuments(List<RetrievedPassage> sorted) {
    final byDoc = <String, List<RetrievedPassage>>{};
    for (final p in sorted) {
      byDoc.putIfAbsent(p.documentId, () => []).add(p);
    }
    if (byDoc.length <= 1) return sorted;

    final out = <RetrievedPassage>[];
    final docLists = byDoc.values.toList();
    int idx = 0;
    bool addedAny = true;
    while (addedAny) {
      addedAny = false;
      for (final list in docLists) {
        if (idx < list.length) {
          out.add(list[idx]);
          addedAny = true;
        }
      }
      idx++;
    }
    return out;
  }

  static bool _isNearDuplicate(String text, List<RetrievedPassage> existing) {
    final candidateTokens = _extractKeywords(text.toLowerCase()).toSet();
    if (candidateTokens.isEmpty) return false;
    for (final item in existing) {
      final otherTokens = _extractKeywords(item.sanitizedContent.toLowerCase()).toSet();
      if (otherTokens.isEmpty) continue;
      final intersection = candidateTokens.intersection(otherTokens).length;
      final union = candidateTokens.union(otherTokens).length;
      if (union > 0 && (intersection / union) >= 0.78) {
        return true;
      }
    }
    return false;
  }

  static double _scoreKeywordMatch({
    required List<String> keywords,
    required String content,
    String? heading,
    required String title,
  }) {
    if (keywords.isEmpty) return 0.1;
    final contentLower = content.toLowerCase();
    final headingLower = (heading ?? '').toLowerCase();
    final titleLower = title.toLowerCase();

    int matchedTerms = 0;
    int headingHits = 0;
    for (final kw in keywords) {
      if (contentLower.contains(kw) || titleLower.contains(kw)) {
        matchedTerms++;
      }
      if (headingLower.contains(kw)) {
        headingHits++;
      }
    }
    final coverage = matchedTerms / keywords.length;
    final headingBonus = headingHits > 0 ? 0.15 : 0.0;
    return (coverage * 0.85 + headingBonus).clamp(0.0, 1.0);
  }

  static List<String> _extractKeywords(String lower) {
    return lower
        .replaceAll(RegExp(r'[^a-z0-9\s]+'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 2 && !_stopWords.contains(w))
        .toSet()
        .toList();
  }

  static List<double> _decodeFloat32Blob(Uint8List bytes) {
    if (bytes.lengthInBytes % 4 != 0) return const [];
    final byteData = ByteData.sublistView(bytes);
    final count = bytes.lengthInBytes ~/ 4;
    return List<double>.generate(
      count,
      (i) => byteData.getFloat32(i * 4, Endian.little),
    );
  }

  static double _cosineSimilarity(List<double> a, List<double> b) {
    if (a.isEmpty || a.length != b.length) return 0.0;
    double dot = 0.0;
    double normA = 0.0;
    double normB = 0.0;
    for (int i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }
    final denom = math.sqrt(normA) * math.sqrt(normB);
    if (denom <= 1e-12) return 0.0;
    return (dot / denom).clamp(0.0, 1.0);
  }
}
