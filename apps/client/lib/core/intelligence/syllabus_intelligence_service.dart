import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../database/database_provider.dart';
import '../database/document_repository.dart';
import '../metadata/metadata_models.dart';
import '../metadata/metadata_repository.dart';
import '../metadata/metadata_service.dart';

enum SyllabusItemCoverage {
  covered,
  partiallyCovered,
  missing,
  insufficientMaterial,
}

class SyllabusTopicMappingView {
  final StudyTopic topic;
  final StudyUnit? unit;
  final StudySubject? subject;
  final SyllabusItemCoverage coverage;
  final List<({Document document, DocumentTopicLink link, int chunkCount})> mappedDocuments;
  final bool hasLowConfidenceMapping;

  const SyllabusTopicMappingView({
    required this.topic,
    this.unit,
    this.subject,
    required this.coverage,
    required this.mappedDocuments,
    required this.hasLowConfidenceMapping,
  });
}

class SyllabusImportSummary {
  final String subjectId;
  final int unitsCreated;
  final int topicsCreated;
  final int subtopicsCreated;
  final int highConfidenceAutoLinks;
  final int lowConfidencePendingReview;

  const SyllabusImportSummary({
    required this.subjectId,
    required this.unitsCreated,
    required this.topicsCreated,
    required this.subtopicsCreated,
    required this.highConfidenceAutoLinks,
    required this.lowConfidencePendingReview,
  });
}

/// Parses academic syllabi into SQLite Subjects -> Units -> Topics -> Subtopics,
/// maps imported documents cleanly (flagging low-confidence links for user review),
/// and allows editing & confirming syllabus mappings.
class SyllabusIntelligenceService {
  final Database _db;
  final MetadataRepository _metaRepo;
  final DocumentRepository _docRepo;
  final MetadataService _metadataService;

  SyllabusIntelligenceService({
    required Database db,
    required MetadataRepository metaRepo,
    required DocumentRepository docRepo,
    required MetadataService metadataService,
  })  : _db = db,
        _metaRepo = metaRepo,
        _docRepo = docRepo,
        _metadataService = metadataService;

  /// Parses structured syllabus lines into Units, Topics, Subtopics, and Prerequisite hints,
  /// then maps existing library documents against them cleanly.
  Future<SyllabusImportSummary> importSyllabusText({
    required String subjectName,
    required String syllabusText,
    bool autoMapDocuments = true,
    bool syncManifest = true,
  }) async {
    final subject = await _metaRepo.findOrCreateSubject(name: subjectName.trim());
    StudyUnit? currentUnit;
    StudyTopic? currentTopic;

    int unitsCount = 0;
    int topicsCount = 0;
    int subtopicsCount = 0;
    final createdTopics = <StudyTopic>[];

    final lines = syllabusText.split(RegExp(r'\r?\n'));
    int unitOrder = 0;

    for (final rawLine in lines) {
      if (rawLine.trim().isEmpty) continue;
      final indent = rawLine.length - rawLine.trimLeft().length;
      final line = rawLine.trim();

      if (RegExp(r'^(unit|module|chapter|part)\s*[0-9ivx]*[:\.\-\s]', caseSensitive: false)
          .hasMatch(line)) {
        unitOrder++;
        currentUnit = await _metaRepo.findOrCreateUnit(
          subjectId: subject.id,
          name: line,
          orderIndex: unitOrder,
        );
        currentTopic = null;
        unitsCount++;
        continue;
      }

      currentUnit ??= await _metaRepo.findOrCreateUnit(
        subjectId: subject.id,
        name: 'General Syllabus',
        orderIndex: 1,
      );

      final isExplicitSubBullet =
          indent >= 2 || line.startsWith('- ') || line.startsWith('* ') || RegExp(r'^\d+\.\d+\.\d+').hasMatch(line);
      final cleaned = line
          .replaceFirst(RegExp(r'^[-*•]\s*'), '')
          .replaceFirst(RegExp(r'^\d+(?:\.\d+)*[\.\):]?\s*'), '')
          .trim();

      if (cleaned.isEmpty) continue;

      if (isExplicitSubBullet && currentTopic != null) {
        final sub = await _metaRepo.findOrCreateTopic(
          name: cleaned,
          unitId: currentUnit.id,
          parentTopicId: currentTopic.id,
        );
        createdTopics.add(sub);
        subtopicsCount++;
      } else {
        // Support comma-separated list on a unit's topic line (e.g. "1. SVM, Decision Trees")
        final items = cleaned.contains(',') && !cleaned.contains('(')
            ? cleaned.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList()
            : [cleaned];
        for (final item in items) {
          final topic = await _metaRepo.findOrCreateTopic(
            name: item,
            unitId: currentUnit.id,
          );
          currentTopic = topic;
          createdTopics.add(topic);
          topicsCount++;
        }
      }
    }

    int highConf = 0;
    int lowConf = 0;

    if (autoMapDocuments && createdTopics.isNotEmpty) {
      final docs = await _docRepo.getAllDocumentsAcrossFolders();
      for (final topic in createdTopics) {
        final topicTokens = _significantTokens(topic.name);
        if (topicTokens.isEmpty) continue;

        for (final doc in docs) {
          final titleLower = doc.title.toLowerCase();
          final chunkRows = await _db.query(
            'document_chunks',
            columns: ['heading', 'content'],
            where: 'document_id = ?',
            whereArgs: [doc.id],
            limit: 12,
          );
          final chunkTextLower = chunkRows
              .map((r) => '${r['heading'] ?? ''} ${r['content'] ?? ''}'.toLowerCase())
              .join(' ');

          int matched = 0;
          bool exactPhrase = chunkTextLower.contains(topic.name.toLowerCase()) ||
              titleLower.contains(topic.name.toLowerCase());
          for (final tok in topicTokens) {
            if (chunkTextLower.contains(tok) || titleLower.contains(tok)) {
              matched++;
            }
          }

          if (matched == 0 && !exactPhrase) continue;
          final coverageRatio = matched / topicTokens.length;
          final double confidence = exactPhrase
              ? 0.85
              : (coverageRatio >= 0.75 ? 0.76 : 0.48);

          if (confidence < 0.45) continue;

          await _metaRepo.linkDocumentToTopic(
            documentId: doc.id,
            topicId: topic.id,
            confidence: confidence,
            isUserConfirmed: false,
            source: 'syllabus_matcher',
          );
          if (confidence >= 0.70) {
            highConf++;
          } else {
            lowConf++;
          }
        }
      }
    }

    if (syncManifest) {
      await _metadataService.exportManifestSnapshot();
    }

    return SyllabusImportSummary(
      subjectId: subject.id,
      unitsCreated: unitsCount,
      topicsCreated: topicsCount,
      subtopicsCreated: subtopicsCount,
      highConfidenceAutoLinks: highConf,
      lowConfidencePendingReview: lowConf,
    );
  }

  /// Computes live syllabus coverage (`covered`, `partiallyCovered`, `missing`, `insufficientMaterial`)
  /// across every recorded topic.
  Future<List<SyllabusTopicMappingView>> getSyllabusCoverageReport({String? subjectId}) async {
    final subjects = {for (final s in await _metaRepo.getSubjects()) s.id: s};
    final units = await _metaRepo.getUnits(subjectId: subjectId);
    final unitById = {for (final u in units) u.id: u};
    final topics = await _metaRepo.getTopics();
    final filteredTopics = subjectId == null
        ? topics
        : topics.where((t) => t.unitId != null && unitById.containsKey(t.unitId)).toList();

    final docs = {for (final d in await _docRepo.getAllDocumentsAcrossFolders()) d.id: d};
    final allLinks = await _metaRepo.getAllDocumentTopicLinks();
    final chunkCountsRows = await _db.rawQuery('''
      SELECT document_id, COUNT(*) AS cnt FROM document_chunks GROUP BY document_id
    ''');
    final chunksByDoc = {
      for (final r in chunkCountsRows)
        r['document_id'] as String: (r['cnt'] as int?) ?? 0,
    };

    final views = <SyllabusTopicMappingView>[];
    for (final topic in filteredTopics) {
      final unit = topic.unitId != null ? unitById[topic.unitId] : null;
      final subject = unit != null ? subjects[unit.subjectId] : null;

      final topicLinks = allLinks.where((l) => l.topicId == topic.id).toList();
      final mapped = <({Document document, DocumentTopicLink link, int chunkCount})>[];
      int totalChunks = 0;
      bool anyLowConfidence = false;

      for (final link in topicLinks) {
        final doc = docs[link.documentId];
        if (doc == null) continue;
        final cnt = chunksByDoc[doc.id] ?? 0;
        totalChunks += cnt;
        if (!link.isUserConfirmed && link.confidence < 0.70) {
          anyLowConfidence = true;
        }
        mapped.add((document: doc, link: link, chunkCount: cnt));
      }

      final SyllabusItemCoverage coverage;
      if (mapped.isEmpty) {
        coverage = SyllabusItemCoverage.missing;
      } else if (anyLowConfidence && !mapped.any((m) => m.link.isUserConfirmed)) {
        coverage = SyllabusItemCoverage.partiallyCovered;
      } else if (totalChunks <= 1 &&
          mapped.every((m) => m.document.indexingStatus != 'indexed')) {
        coverage = SyllabusItemCoverage.insufficientMaterial;
      } else if (totalChunks >= 1 || mapped.any((m) => m.link.isUserConfirmed)) {
        coverage = SyllabusItemCoverage.covered;
      } else {
        coverage = SyllabusItemCoverage.partiallyCovered;
      }

      views.add(
        SyllabusTopicMappingView(
          topic: topic,
          unit: unit,
          subject: subject,
          coverage: coverage,
          mappedDocuments: mapped,
          hasLowConfidenceMapping: anyLowConfidence,
        ),
      );
    }

    return views;
  }

  /// User review action: confirms a low-confidence syllabus-to-document association.
  Future<void> confirmMapping({
    required String documentId,
    required String topicId,
    bool syncManifest = true,
  }) async {
    await _metaRepo.linkDocumentToTopic(
      documentId: documentId,
      topicId: topicId,
      confidence: 1.0,
      isUserConfirmed: true,
      source: 'user',
    );
    if (syncManifest) {
      await _metadataService.exportManifestSnapshot();
    }
  }

  Future<void> removeMapping({
    required String documentId,
    required String topicId,
    bool syncManifest = true,
  }) async {
    await _metaRepo.unlinkDocumentFromTopic(documentId, topicId);
    if (syncManifest) {
      await _metadataService.exportManifestSnapshot();
    }
  }

  Future<void> renameTopic(String topicId, String newName) async {
    await _db.update(
      'topics',
      {'name': newName.trim()},
      where: 'id = ?',
      whereArgs: [topicId],
    );
    await _metadataService.exportManifestSnapshot();
  }

  static List<String> _significantTokens(String text) {
    const ignore = {'and', 'the', 'for', 'with', 'into', 'from', 'unit', 'introduction'};
    return text
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 3 && !ignore.contains(w))
        .toList();
  }
}

final syllabusIntelligenceServiceProvider = FutureProvider<SyllabusIntelligenceService>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  final metaRepo = await ref.watch(metadataRepositoryProvider.future);
  final docRepo = await ref.watch(documentRepositoryProvider.future);
  final metadataService = await ref.watch(metadataServiceProvider.future);
  return SyllabusIntelligenceService(
    db: db,
    metaRepo: metaRepo,
    docRepo: docRepo,
    metadataService: metadataService,
  );
});
