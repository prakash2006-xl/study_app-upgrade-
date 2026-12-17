import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/database_provider.dart';
import '../metadata/metadata_repository.dart';

class RevisionPlanRecord {
  final String id;
  final String title;
  final String? subjectId;
  final String? topicId;
  final DateTime? examDate;
  final DateTime scheduledDate;
  final int priority; // 1 = High (weak/urgent), 2 = Medium, 3 = Low
  final bool isCompleted;
  final DateTime createdAt;

  const RevisionPlanRecord({
    required this.id,
    required this.title,
    this.subjectId,
    this.topicId,
    this.examDate,
    required this.scheduledDate,
    this.priority = 2,
    this.isCompleted = false,
    required this.createdAt,
  });

  factory RevisionPlanRecord.fromMap(Map<String, dynamic> map) {
    return RevisionPlanRecord(
      id: map['id'] as String,
      title: map['title'] as String,
      subjectId: map['subject_id'] as String?,
      topicId: map['topic_id'] as String?,
      examDate: map['exam_date'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['exam_date'] as int)
          : null,
      scheduledDate: DateTime.fromMillisecondsSinceEpoch(map['scheduled_date'] as int),
      priority: (map['priority'] as int?) ?? 2,
      isCompleted: ((map['is_completed'] as int?) ?? 0) == 1,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'subject_id': subjectId,
      'topic_id': topicId,
      'exam_date': examDate?.millisecondsSinceEpoch,
      'scheduled_date': scheduledDate.millisecondsSinceEpoch,
      'priority': priority,
      'is_completed': isCompleted ? 1 : 0,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }
}

/// Manages topic-wise revision schedules, exam dates, weak-topic prioritization,
/// completion tracking, and user-controlled rescheduling in SQLite `revision_plans`.
class RevisionPlannerService {
  final Database _db;
  final MetadataRepository _metaRepo;
  final Uuid _uuid = const Uuid();

  RevisionPlannerService(this._db, this._metaRepo);

  Future<RevisionPlanRecord> createPlanItem({
    required String title,
    String? subjectId,
    String? topicId,
    DateTime? examDate,
    required DateTime scheduledDate,
    int priority = 2,
  }) async {
    final record = RevisionPlanRecord(
      id: _uuid.v4(),
      title: title.trim(),
      subjectId: subjectId,
      topicId: topicId,
      examDate: examDate,
      scheduledDate: scheduledDate,
      priority: priority.clamp(1, 3),
      isCompleted: false,
      createdAt: DateTime.now(),
    );
    await _db.insert('revision_plans', record.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    return record;
  }

  /// Generates a revision plan before [examDate] prioritizing weak/low-mastery topics first.
  Future<List<RevisionPlanRecord>> generateWeakTopicSchedule({
    required DateTime examDate,
    String? subjectId,
    int maxTopicsPerDay = 2,
    DateTime? startDateOverride,
  }) async {
    final topics = await _metaRepo.getTopics();
    final units = await _metaRepo.getUnits(subjectId: subjectId);
    final allowedUnitIds = units.map((u) => u.id).toSet();
    final filteredTopics = subjectId == null
        ? topics
        : topics.where((t) => t.unitId != null && allowedUnitIds.contains(t.unitId)).toList();

    if (filteredTopics.isEmpty) return const [];

    final masteryRows = await _db.query('topic_mastery');
    final masteryByTopic = {
      for (final row in masteryRows) row['topic_id'] as String: row,
    };

    // Rank weakest/most mistake-prone topics first (priority 1 = weakest).
    final ranked = <({String id, String name, double mastery, int mistakes})>[];
    for (final t in filteredTopics) {
      final row = masteryByTopic[t.id];
      final score = (row?['mastery_score'] as num?)?.toDouble() ?? 0.0;
      final mistakes = (row?['mistake_count'] as int?) ?? 0;
      ranked.add((id: t.id, name: t.name, mastery: score, mistakes: mistakes));
    }

    ranked.sort((a, b) {
      final cmpScore = a.mastery.compareTo(b.mastery);
      if (cmpScore != 0) return cmpScore;
      return b.mistakes.compareTo(a.mistakes);
    });

    final start = startDateOverride ?? DateTime.now();
    final totalDays = examDate.difference(start).inDays.clamp(1, 90);
    final created = <RevisionPlanRecord>[];

    for (int idx = 0; idx < ranked.length; idx++) {
      final item = ranked[idx];
      final dayOffset = (idx ~/ maxTopicsPerDay) % totalDays;
      final scheduled = DateTime(start.year, start.month, start.day).add(Duration(days: dayOffset));
      final priority = item.mastery < 0.5 || item.mistakes >= 2
          ? 1
          : (item.mastery < 0.8 ? 2 : 3);

      final plan = await createPlanItem(
        title: 'Revise: ${item.name}',
        subjectId: subjectId,
        topicId: item.id,
        examDate: examDate,
        scheduledDate: scheduled,
        priority: priority,
      );
      created.add(plan);
    }
    return created;
  }

  Future<void> toggleCompleted(String id, bool completed) async {
    await _db.update(
      'revision_plans',
      {'is_completed': completed ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> reschedulePlanItem(String id, DateTime newDate) async {
    await _db.update(
      'revision_plans',
      {'scheduled_date': newDate.millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deletePlanItem(String id) async {
    await _db.delete('revision_plans', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<RevisionPlanRecord>> getAllPlans() async {
    final rows = await _db.query(
      'revision_plans',
      orderBy: 'is_completed ASC, priority ASC, scheduled_date ASC',
    );
    return rows.map(RevisionPlanRecord.fromMap).toList();
  }
}

final revisionPlannerServiceProvider = FutureProvider<RevisionPlannerService>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  final metaRepo = await ref.watch(metadataRepositoryProvider.future);
  return RevisionPlannerService(db, metaRepo);
});
