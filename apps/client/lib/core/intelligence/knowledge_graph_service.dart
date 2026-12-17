import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../database/database_provider.dart';
import '../metadata/metadata_models.dart';
import '../metadata/metadata_repository.dart';
import '../metadata/metadata_service.dart';
import 'student_intelligence_service.dart';

class GraphQueryResult {
  final String query;
  final String matchedPattern;
  final List<StudyTopic> matchedTopics;
  final String explanation;

  const GraphQueryResult({
    required this.query,
    required this.matchedPattern,
    required this.matchedTopics,
    required this.explanation,
  });
}

/// Manages persistent academic concept relationships and answers prerequisite,
/// dependency, coverage, and practice-gap graph queries.
class KnowledgeGraphService {
  final Database _db;
  final MetadataRepository _metaRepo;
  final MetadataService _metadataService;
  final StudentIntelligenceService _intelligenceService;

  KnowledgeGraphService({
    required Database db,
    required MetadataRepository metaRepo,
    required MetadataService metadataService,
    required StudentIntelligenceService intelligenceService,
  })  : _db = db,
        _metaRepo = metaRepo,
        _metadataService = metadataService,
        _intelligenceService = intelligenceService;

  Future<KnowledgeRelationshipRecord> addRelationship({
    required String sourceTopicId,
    required String targetTopicId,
    required String relationshipType,
    double weight = 1.0,
    bool syncManifest = true,
  }) async {
    final record = await _metaRepo.upsertKnowledgeRelationship(
      sourceTopicId: sourceTopicId,
      targetTopicId: targetTopicId,
      relationshipType: relationshipType,
      weight: weight,
    );
    if (syncManifest) {
      await _metadataService.exportManifestSnapshot();
    }
    return record;
  }

  Future<void> removeRelationship(String relationshipId, {bool syncManifest = true}) async {
    await _db.delete(
      'knowledge_relationships',
      where: 'id = ?',
      whereArgs: [relationshipId],
    );
    if (syncManifest) {
      await _metadataService.exportManifestSnapshot();
    }
  }

  /// Returns ordered prerequisite topics that should be studied BEFORE [topicId]
  /// (walking incoming `prerequisite` edges transitively without cycles).
  Future<List<StudyTopic>> getPrerequisitesFor(String topicId) async {
    final allTopics = {for (final t in await _metaRepo.getTopics()) t.id: t};
    final allEdges = await _metaRepo.getAllRelationships();

    final visited = <String>{topicId};
    final result = <StudyTopic>[];

    void walk(String currentId) {
      for (final edge in allEdges) {
        if (edge.targetTopicId == currentId && edge.relationshipType == 'prerequisite') {
          final prereqId = edge.sourceTopicId;
          if (visited.add(prereqId)) {
            walk(prereqId);
            final topic = allTopics[prereqId];
            if (topic != null) result.add(topic);
          }
        }
      }
    }

    walk(topicId);
    return result;
  }

  /// Returns topics that directly or transitively depend on [topicId] via `prerequisite`.
  Future<List<StudyTopic>> getDependentTopics(String topicId) async {
    final allTopics = {for (final t in await _metaRepo.getTopics()) t.id: t};
    final allEdges = await _metaRepo.getAllRelationships();

    final visited = <String>{topicId};
    final queue = <String>[topicId];
    final result = <StudyTopic>[];

    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      for (final edge in allEdges) {
        if (edge.sourceTopicId == current && edge.relationshipType == 'prerequisite') {
          final depId = edge.targetTopicId;
          if (visited.add(depId)) {
            queue.add(depId);
            final topic = allTopics[depId];
            if (topic != null) result.add(topic);
          }
        }
      }
    }
    return result;
  }

  /// Answers natural-language academic graph & syllabus intelligence questions.
  Future<GraphQueryResult> answerGraphQuestion(String query) async {
    final trimmed = query.trim();
    final lower = trimmed.toLowerCase();
    final topics = await _metaRepo.getTopics();

    StudyTopic? findMentionedTopic() {
      StudyTopic? best;
      for (final t in topics) {
        if (t.name.length >= 2 && lower.contains(t.name.toLowerCase())) {
          if (best == null || t.name.length > best.name.length) {
            best = t;
          }
        }
      }
      return best;
    }

    if (RegExp(r'\b(no uploaded material|missing material|missing study|uncovered|no material)\b')
        .hasMatch(lower)) {
      final snap = await _intelligenceService.computeSnapshot();
      final missing = snap.missingMaterialTopics;
      final missingTopics = [
        for (final m in missing)
          topics.firstWhere(
            (t) => t.id == m.topicId,
            orElse: () => StudyTopic(id: m.topicId, name: m.topicName, createdAt: DateTime.now()),
          ),
      ];
      return GraphQueryResult(
        query: trimmed,
        matchedPattern: 'missing_materials',
        matchedTopics: missingTopics,
        explanation: missingTopics.isEmpty
            ? 'All recorded syllabus topics currently have linked study materials.'
            : 'Syllabus topics with no uploaded materials (${missingTopics.length}): ${missingTopics.map((t) => t.name).join(', ')}.',
      );
    }

    if (RegExp(r'\b(need more practice|needs practice|weak topic|more practice|practiced)\b')
        .hasMatch(lower)) {
      final snap = await _intelligenceService.computeSnapshot();
      final needPracticeIds = {
        ...snap.weakTopics.map((t) => t.topicId),
        ...snap.insufficientPracticeTopics.map((t) => t.topicId),
      };
      final matched = topics.where((t) => needPracticeIds.contains(t.id)).toList();
      return GraphQueryResult(
        query: trimmed,
        matchedPattern: 'practice_gaps',
        matchedTopics: matched,
        explanation: matched.isEmpty
            ? 'All recorded topics have recent practice activity and strong mastery.'
            : 'Topics needing more practice (${matched.length}): ${matched.map((t) => t.name).join(', ')}.',
      );
    }

    if (RegExp(r'\b(study before|before studying|prerequisite|prerequisites for)\b').hasMatch(lower)) {
      final target = findMentionedTopic();
      if (target == null) {
        return GraphQueryResult(
          query: trimmed,
          matchedPattern: 'prerequisites',
          matchedTopics: const [],
          explanation: 'Could not find that topic in your knowledge graph yet.',
        );
      }
      final prereqs = await getPrerequisitesFor(target.id);
      return GraphQueryResult(
        query: trimmed,
        matchedPattern: 'prerequisites',
        matchedTopics: prereqs,
        explanation: prereqs.isEmpty
            ? 'No prerequisites recorded before ${target.name}.'
            : 'Recommended prerequisite sequence before ${target.name}: ${prereqs.map((t) => t.name).join(' -> ')}.',
      );
    }

    if (RegExp(r'\b(depend on|depends on|unlock|leads to|after)\b').hasMatch(lower)) {
      final source = findMentionedTopic();
      if (source == null) {
        return GraphQueryResult(
          query: trimmed,
          matchedPattern: 'dependents',
          matchedTopics: const [],
          explanation: 'Could not find that topic in your knowledge graph yet.',
        );
      }
      final deps = await getDependentTopics(source.id);
      return GraphQueryResult(
        query: trimmed,
        matchedPattern: 'dependents',
        matchedTopics: deps,
        explanation: deps.isEmpty
            ? 'No dependent topics are linked after ${source.name} yet.'
            : 'Topics that depend on ${source.name}: ${deps.map((t) => t.name).join(', ')}.',
      );
    }

    final mentioned = findMentionedTopic();
    if (mentioned != null) {
      final edges = await _metaRepo.getRelationshipsForTopic(mentioned.id);
      final byId = {for (final t in topics) t.id: t};
      final neighborIds = edges
          .map((e) => e.sourceTopicId == mentioned.id ? e.targetTopicId : e.sourceTopicId)
          .toSet();
      final neighbors = neighborIds.map((id) => byId[id]).whereType<StudyTopic>().toList();
      return GraphQueryResult(
        query: trimmed,
        matchedPattern: 'topic_neighbors',
        matchedTopics: neighbors,
        explanation: neighbors.isEmpty
            ? '${mentioned.name} has ${edges.length} recorded relationships.'
            : 'Connected concepts for ${mentioned.name}: ${neighbors.map((t) => t.name).join(', ')}.',
      );
    }

    return GraphQueryResult(
      query: trimmed,
      matchedPattern: 'unmatched',
      matchedTopics: const [],
      explanation:
          'Ask about prerequisites ("What should I study before X?"), dependents ("Which topics depend on Y?"), missing materials, or practice gaps.',
    );
  }
}

final knowledgeGraphServiceProvider = FutureProvider<KnowledgeGraphService>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  final metaRepo = await ref.watch(metadataRepositoryProvider.future);
  final metadataService = await ref.watch(metadataServiceProvider.future);
  final intelligenceService = await ref.watch(studentIntelligenceServiceProvider.future);
  return KnowledgeGraphService(
    db: db,
    metaRepo: metaRepo,
    metadataService: metadataService,
    intelligenceService: intelligenceService,
  );
});
