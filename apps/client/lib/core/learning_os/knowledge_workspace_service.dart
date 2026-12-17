import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../database/dashboard_repository.dart';
import '../database/database_provider.dart';
import '../metadata/metadata_models.dart';
import '../metadata/metadata_repository.dart';

class ExtractedFormulaEntry {
  final String expression;
  final String documentTitle;
  final int pageNumber;
  final String? heading;

  const ExtractedFormulaEntry({
    required this.expression,
    required this.documentTitle,
    required this.pageNumber,
    this.heading,
  });

  String get citation => '[$documentTitle, p.$pageNumber]';
}

class ConceptMapSnapshot {
  final List<StudyTopic> topics;
  final List<KnowledgeRelationshipRecord> relationships;

  const ConceptMapSnapshot({
    required this.topics,
    required this.relationships,
  });
}

/// Powers interactive Knowledge Workspace views: Concept Maps, Formula Sheets,
/// Concept Timelines/Mermaid Diagrams, and Editable Source-Linked Study Notes.
class KnowledgeWorkspaceService {
  final Database _db;
  final MetadataRepository _metaRepo;
  final DashboardRepository _dashboardRepo;

  KnowledgeWorkspaceService(this._db, this._metaRepo, this._dashboardRepo);

  Future<ConceptMapSnapshot> loadConceptMap() async {
    final topics = await _metaRepo.getTopics();
    final rels = await _metaRepo.getAllRelationships();
    return ConceptMapSnapshot(topics: topics, relationships: rels);
  }

  Future<KnowledgeRelationshipRecord> linkConcepts({
    required String sourceTopicId,
    required String targetTopicId,
    required String relationshipType,
    double weight = 1.0,
  }) {
    return _metaRepo.upsertKnowledgeRelationship(
      sourceTopicId: sourceTopicId,
      targetTopicId: targetTopicId,
      relationshipType: relationshipType,
      weight: weight,
    );
  }

  /// Scans indexed study chunks offline to build a cited Formula & Equation Sheet.
  Future<List<ExtractedFormulaEntry>> extractFormulaSheet({String? documentId}) async {
    final whereSql = documentId != null ? 'WHERE dc.document_id = ?' : '';
    final args = documentId != null ? [documentId] : <Object?>[];
    final rows = await _db.rawQuery('''
      SELECT dc.content, dc.page_number, dc.heading, d.title AS doc_title
      FROM document_chunks dc
      INNER JOIN documents d ON d.id = dc.document_id
      $whereSql
      ORDER BY d.title ASC, dc.page_number ASC
      LIMIT 120
    ''', args);

    final seen = <String>{};
    final out = <ExtractedFormulaEntry>[];

    for (final row in rows) {
      final content = row['content'] as String;
      final docTitle = row['doc_title'] as String;
      final page = (row['page_number'] as int?) ?? 1;
      final heading = row['heading'] as String?;

      for (final rawLine in content.split('\n')) {
        final line = rawLine.trim();
        if (line.length < 3 || line.length > 140) continue;
        if (RegExp(r'[=∑∫√±≤≥≈]|->|\^[0-9a-zA-Z]').hasMatch(line) &&
            !line.startsWith('[') &&
            line.split(' ').length <= 16) {
          if (seen.add(line)) {
            out.add(
              ExtractedFormulaEntry(
                expression: line,
                documentTitle: docTitle,
                pageNumber: page,
                heading: heading,
              ),
            );
          }
        }
      }
    }
    return out;
  }

  /// Generates a valid Mermaid concept graph string directly from SQLite topics & edges.
  Future<String> buildMermaidConceptDiagram() async {
    final snapshot = await loadConceptMap();
    final byId = {for (final t in snapshot.topics) t.id: t};
    final buffer = StringBuffer()..writeln('flowchart LR');
    if (snapshot.relationships.isEmpty) {
      for (final t in snapshot.topics.take(6)) {
        final idSafe = t.id.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
        buffer.writeln('  $idSafe["${t.name.replaceAll('"', "'")}"]');
      }
    } else {
      for (final edge in snapshot.relationships) {
        final src = byId[edge.sourceTopicId];
        final dst = byId[edge.targetTopicId];
        if (src == null || dst == null) continue;
        final srcId = src.id.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
        final dstId = dst.id.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
        buffer.writeln(
          '  $srcId["${src.name.replaceAll('"', "'")}"] -->|${edge.relationshipType}| $dstId["${dst.name.replaceAll('"', "'")}"]',
        );
      }
    }
    return buffer.toString().trim();
  }

  Future<List<QuickNote>> getEditableNotes() => _dashboardRepo.getRecentQuickNotes(limit: 50);

  Future<void> saveEditableNote({
    required String id,
    required String title,
    required String content,
  }) async {
    final existing = await _db.query('quick_notes', where: 'id = ?', whereArgs: [id], limit: 1);
    if (existing.isEmpty) {
      await _dashboardRepo.insertQuickNote(
        QuickNote(
          id: id,
          title: title.trim(),
          content: content.trim(),
          createdAt: DateTime.now(),
        ),
      );
    } else {
      await _db.update(
        'quick_notes',
        {'title': title.trim(), 'content': content.trim()},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
  }
}

final knowledgeWorkspaceServiceProvider = FutureProvider<KnowledgeWorkspaceService>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  final metaRepo = await ref.watch(metadataRepositoryProvider.future);
  final dashRepo = await ref.watch(dashboardRepositoryProvider.future);
  return KnowledgeWorkspaceService(db, metaRepo, dashRepo);
});
