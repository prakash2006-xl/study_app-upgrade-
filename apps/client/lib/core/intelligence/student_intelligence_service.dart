import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../database/database_provider.dart';
import 'student_intelligence_models.dart';

/// Computes real learning analytics, weak-topic & repeated-mistake diagnostics,
/// data-grounded study recommendations, and uncertainty-aware Exam Readiness strictly
/// from recorded SQLite study activity.
class StudentIntelligenceService {
  final Database _db;

  StudentIntelligenceService(this._db);

  Future<StudentIntelligenceSnapshot> computeSnapshot({DateTime? nowOverride}) async {
    final now = nowOverride ?? DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    final sevenDaysAgoMs = startOfToday.subtract(const Duration(days: 6)).millisecondsSinceEpoch;
    final staleRevisionCutoffMs = now.subtract(const Duration(days: 5)).millisecondsSinceEpoch;

    // 1. Topics hierarchy with optional subject names
    final topicRows = await _db.rawQuery('''
      SELECT t.id, t.name, s.name AS subject_name
      FROM topics t
      LEFT JOIN units u ON u.id = t.unit_id
      LEFT JOIN subjects s ON s.id = u.subject_id
      ORDER BY t.name ASC
    ''');

    // 2. Document associations & indexing state per topic
    final docTopicRows = await _db.rawQuery('''
      SELECT dt.topic_id, d.id AS document_id, d.indexing_status
      FROM document_topics dt
      INNER JOIN documents d ON d.id = dt.document_id
    ''');
    final docsPerTopic = <String, List<({String id, String indexingStatus})>>{};
    for (final r in docTopicRows) {
      final tid = r['topic_id'] as String;
      docsPerTopic.putIfAbsent(tid, () => []).add((
        id: r['document_id'] as String,
        indexingStatus: (r['indexing_status'] as String?) ?? 'pending',
      ));
    }

    // 3. Mastery records
    final masteryRows = await _db.query('topic_mastery');
    final masteryByTopic = {for (final r in masteryRows) r['topic_id'] as String: r};

    // 4. Quiz attempts
    final quizAttemptRows = await _db.query('quiz_attempts');
    final double overallQuizAccuracy = quizAttemptRows.isEmpty
        ? 0.0
        : quizAttemptRows
                .map((r) => (r['score'] as num).toDouble())
                .reduce((a, b) => a + b) /
            quizAttemptRows.length;

    // 5. Flashcards & retention
    final flashcardRows = await _db.query('flashcards');
    final flashcardsByTopic = <String, List<Map<String, dynamic>>>{};
    int cardsWithGoodHistory = 0;
    for (final r in flashcardRows) {
      final tid = r['topic_id'] as String?;
      if (tid != null && tid.isNotEmpty) {
        flashcardsByTopic.putIfAbsent(tid, () => []).add(r);
      }
      final reps = (r['repetitions'] as int?) ?? 0;
      final lapses = (r['lapses'] as int?) ?? 0;
      if (reps >= 1 && lapses < 2) {
        cardsWithGoodHistory++;
      }
    }
    final double overallRetention =
        flashcardRows.isEmpty ? 0.0 : (cardsWithGoodHistory / flashcardRows.length).clamp(0.0, 1.0);

    // 6. Revision plans
    final revisionRows = await _db.query('revision_plans');
    final completedRevisions =
        revisionRows.where((r) => ((r['is_completed'] as int?) ?? 0) == 1).length;
    final double revisionCompletionRate =
        revisionRows.isEmpty ? 0.0 : completedRevisions / revisionRows.length;

    // 7. Study sessions consistency & today's total
    final sessionRows = await _db.query('study_sessions');
    final activeDaysLast7d = <String>{};
    int studySecondsToday = 0;
    for (final r in sessionRows) {
      final startMs = r['start_time'] as int;
      final dur = (r['duration_seconds'] as int?) ?? 0;
      if (startMs >= sevenDaysAgoMs) {
        final dt = DateTime.fromMillisecondsSinceEpoch(startMs);
        activeDaysLast7d.add('${dt.year}-${dt.month}-${dt.day}');
      }
      if (startMs >= startOfToday.millisecondsSinceEpoch) {
        studySecondsToday += dur;
      }
    }

    // 8. Build per-topic health diagnostics
    final topicHealth = <TopicHealthSnapshot>[];
    int coveredTopicsCount = 0;

    for (final tRow in topicRows) {
      final tid = tRow['id'] as String;
      final tName = tRow['name'] as String;
      final subjName = tRow['subject_name'] as String?;

      final linkedDocs = docsPerTopic[tid] ?? const [];
      final indexedCount = linkedDocs.where((d) => d.indexingStatus == 'indexed').length;

      final SyllabusCoverageState coverage;
      if (linkedDocs.isEmpty) {
        coverage = SyllabusCoverageState.missing;
      } else if (indexedCount == linkedDocs.length) {
        coverage = SyllabusCoverageState.covered;
        coveredTopicsCount++;
      } else {
        coverage = SyllabusCoverageState.partial;
      }

      final mRow = masteryByTopic[tid];
      final double masteryScore = (mRow?['mastery_score'] as num?)?.toDouble() ?? 0.0;
      final double quizAcc = (mRow?['quiz_accuracy'] as num?)?.toDouble() ?? 0.0;
      final double retention = (mRow?['flashcard_retention'] as num?)?.toDouble() ?? 0.0;
      final int mistakes = (mRow?['mistake_count'] as int?) ?? 0;
      final int? lastStudiedMs = mRow?['last_studied_at'] as int?;
      final DateTime? lastStudied =
          lastStudiedMs != null ? DateTime.fromMillisecondsSinceEpoch(lastStudiedMs) : null;

      final topicCards = flashcardsByTopic[tid] ?? const [];
      final bool hasPendingRevision = revisionRows.any(
        (r) => r['topic_id'] == tid && ((r['is_completed'] as int?) ?? 0) == 0,
      );
      final bool isStale = lastStudiedMs == null || lastStudiedMs < staleRevisionCutoffMs;
      final bool needsRevision = hasPendingRevision || masteryScore < 0.65 || isStale;
      final bool insufficientPractice =
          mRow == null && topicCards.isEmpty;

      topicHealth.add(
        TopicHealthSnapshot(
          topicId: tid,
          topicName: tName,
          subjectName: subjName,
          masteryScore: masteryScore,
          quizAccuracy: quizAcc,
          flashcardRetention: retention,
          mistakeCount: mistakes,
          linkedDocumentsCount: linkedDocs.length,
          indexedDocumentsCount: indexedCount,
          flashcardCount: topicCards.length,
          coverageState: coverage,
          needsRevision: needsRevision,
          insufficientPractice: insufficientPractice,
          lastStudiedAt: lastStudied,
        ),
      );
    }

    final weakTopics = topicHealth.where((t) => t.isWeak && !t.insufficientPractice).toList();
    final repeatedMistakes = topicHealth.where((t) => t.mistakeCount >= 2).toList();
    final needingRevision = topicHealth.where((t) => t.needsRevision).toList();
    final missingMaterials =
        topicHealth.where((t) => t.coverageState == SyllabusCoverageState.missing).toList();
    final insufficientPractice = topicHealth.where((t) => t.insufficientPractice).toList();

    final double syllabusCoverageRate =
        topicRows.isEmpty ? 0.0 : coveredTopicsCount / topicRows.length;

    // 9. Compute Exam Readiness with explicit data-completeness uncertainty
    final readiness = _computeExamReadiness(
      topics: topicHealth,
      quizAccuracy: overallQuizAccuracy,
      quizAttemptCount: quizAttemptRows.length,
      retention: overallRetention,
      flashcardCount: flashcardRows.length,
      syllabusCoverage: syllabusCoverageRate,
      revisionCompletion: revisionCompletionRate,
      revisionCount: revisionRows.length,
      consistencyDays7d: activeDaysLast7d.length,
    );

    // 10. Generate grounded next-step recommendations (never invented)
    final recommendations = _buildRecommendations(
      repeatedMistakes: repeatedMistakes,
      weakTopics: weakTopics,
      missingMaterials: missingMaterials,
      insufficientPractice: insufficientPractice,
      needingRevision: needingRevision,
    );

    return StudentIntelligenceSnapshot(
      totalTopics: topicRows.length,
      overallQuizAccuracy: overallQuizAccuracy,
      quizAttemptCount: quizAttemptRows.length,
      overallRetention: overallRetention,
      totalFlashcards: flashcardRows.length,
      revisionCompletionRate: revisionCompletionRate,
      totalRevisionItems: revisionRows.length,
      studyConsistencyDays7d: activeDaysLast7d.length,
      studySecondsToday: studySecondsToday,
      syllabusCoverageRate: syllabusCoverageRate,
      topicHealth: topicHealth,
      weakTopics: weakTopics,
      repeatedMistakeTopics: repeatedMistakes,
      topicsNeedingRevision: needingRevision,
      missingMaterialTopics: missingMaterials,
      insufficientPracticeTopics: insufficientPractice,
      recommendations: recommendations,
      readiness: readiness,
    );
  }

  ExamReadinessEstimate _computeExamReadiness({
    required List<TopicHealthSnapshot> topics,
    required double quizAccuracy,
    required int quizAttemptCount,
    required double retention,
    required int flashcardCount,
    required double syllabusCoverage,
    required double revisionCompletion,
    required int revisionCount,
    required int consistencyDays7d,
  }) {
    final bool hasTopics = topics.isNotEmpty;
    final bool hasQuizzes = quizAttemptCount > 0;
    final bool hasFlashcards = flashcardCount > 0;
    final bool hasRevisions = revisionCount > 0;
    final bool hasSessions = consistencyDays7d > 0;

    final int signalsPresent = [
      hasTopics,
      hasQuizzes,
      hasFlashcards,
      hasRevisions,
      hasSessions,
    ].where((b) => b).length;

    final double completeness = signalsPresent / 5.0;
    if (signalsPresent == 0) {
      return const ExamReadinessEstimate(
        pointEstimate: 0.0,
        lowerBound: 0.0,
        upperBound: 0.0,
        uncertaintyMargin: 0.0,
        dataCompleteness: 0.0,
        hasSufficientData: false,
        uncertaintyExplanation:
            'Insufficient recorded learning history to estimate readiness. Import study documents, complete quizzes, or review flashcards first. Estimates never guarantee exam results.',
        componentScores: {},
      );
    }

    final practicedTopics = topics.where((t) => !t.insufficientPractice).toList();
    final double avgMastery = practicedTopics.isEmpty
        ? 0.0
        : practicedTopics.map((t) => t.masteryScore).reduce((a, b) => a + b) / practicedTopics.length;
    final double consistencyScore = (consistencyDays7d / 5.0).clamp(0.0, 1.0);
    final double revisionScore =
        hasRevisions ? ((revisionCompletion * 0.7) + (consistencyScore * 0.3)) : consistencyScore * 0.5;

    final point = (0.25 * avgMastery +
            0.25 * quizAccuracy +
            0.20 * retention +
            0.15 * syllabusCoverage +
            0.15 * revisionScore)
        .clamp(0.0, 1.0);

    // Uncertainty widens when practice signals are missing (e.g. ±0.24 down to ±0.08).
    final margin = (0.28 - (completeness * 0.20)).clamp(0.08, 0.28);
    final lower = (point - margin).clamp(0.0, 1.0);
    final upper = (point + margin).clamp(0.0, 1.0);

    final missingSignals = <String>[
      if (!hasTopics) 'syllabus topics',
      if (!hasQuizzes) 'quiz attempts',
      if (!hasFlashcards) 'flashcard reviews',
      if (!hasRevisions) 'revision schedules',
      if (!hasSessions) 'study sessions',
    ];

    final explanation = missingSignals.isEmpty
        ? 'High data coverage (uncertainty ±${(margin * 100).round()}%). Readiness summarizes recorded mastery & practice and never guarantees exam results.'
        : 'Moderate/high uncertainty (±${(margin * 100).round()}%) because no data exists yet for: ${missingSignals.join(', ')}. Readiness is an empirical estimate only and never guarantees exam results.';

    return ExamReadinessEstimate(
      pointEstimate: point,
      lowerBound: lower,
      upperBound: upper,
      uncertaintyMargin: margin,
      dataCompleteness: completeness,
      hasSufficientData: completeness >= 0.4,
      uncertaintyExplanation: explanation,
      componentScores: {
        'topic_mastery': avgMastery,
        'quiz_accuracy': quizAccuracy,
        'retention': retention,
        'syllabus_coverage': syllabusCoverage,
        'revision_consistency': revisionScore,
      },
    );
  }

  List<StudyRecommendation> _buildRecommendations({
    required List<TopicHealthSnapshot> repeatedMistakes,
    required List<TopicHealthSnapshot> weakTopics,
    required List<TopicHealthSnapshot> missingMaterials,
    required List<TopicHealthSnapshot> insufficientPractice,
    required List<TopicHealthSnapshot> needingRevision,
  }) {
    final recs = <StudyRecommendation>[];

    for (final t in repeatedMistakes.take(2)) {
      recs.add(
        StudyRecommendation(
          priority: 1,
          category: 'repeated_mistakes',
          title: 'Address repeated mistakes in ${t.topicName}',
          rationale:
              '${t.mistakeCount} recorded mistakes with ${(t.masteryScore * 100).round()}% mastery.',
          topicId: t.topicId,
        ),
      );
    }

    for (final t in missingMaterials.take(2)) {
      recs.add(
        StudyRecommendation(
          priority: 1,
          category: 'missing_material',
          title: 'Import study notes for ${t.topicName}',
          rationale: 'Topic exists in syllabus hierarchy with 0 linked documents.',
          topicId: t.topicId,
        ),
      );
    }

    for (final t in weakTopics.take(2)) {
      if (recs.any((r) => r.topicId == t.topicId)) continue;
      recs.add(
        StudyRecommendation(
          priority: 2,
          category: 'weak_topic',
          title: 'Strengthen weak topic: ${t.topicName}',
          rationale:
              'Recorded mastery is ${(t.masteryScore * 100).round()}% (quiz ${(t.quizAccuracy * 100).round()}%).',
          topicId: t.topicId,
        ),
      );
    }

    for (final t in insufficientPractice.take(2)) {
      if (recs.any((r) => r.topicId == t.topicId)) continue;
      recs.add(
        StudyRecommendation(
          priority: 2,
          category: 'practice_needed',
          title: 'Take a practice quiz or review flashcards for ${t.topicName}',
          rationale: 'No quiz or spaced-repetition attempts recorded for this topic yet.',
          topicId: t.topicId,
        ),
      );
    }

    for (final t in needingRevision.take(2)) {
      if (recs.any((r) => r.topicId == t.topicId)) continue;
      recs.add(
        StudyRecommendation(
          priority: 3,
          category: 'revision_due',
          title: 'Complete pending revision for ${t.topicName}',
          rationale: 'Scheduled revision pending or last review is due.',
          topicId: t.topicId,
        ),
      );
    }

    return recs;
  }
}

final studentIntelligenceServiceProvider = FutureProvider<StudentIntelligenceService>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  return StudentIntelligenceService(db);
});

final studentIntelligenceSnapshotProvider = FutureProvider<StudentIntelligenceSnapshot>((ref) async {
  final service = await ref.watch(studentIntelligenceServiceProvider.future);
  return service.computeSnapshot();
});
