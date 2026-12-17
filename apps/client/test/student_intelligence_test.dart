import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_learning_os_client/core/database/dashboard_repository.dart';
import 'package:personal_learning_os_client/core/database/database_service.dart';
import 'package:personal_learning_os_client/core/database/document_repository.dart';
import 'package:personal_learning_os_client/core/intelligence/student_intelligence_models.dart';
import 'package:personal_learning_os_client/core/intelligence/student_intelligence_service.dart';
import 'package:personal_learning_os_client/core/learning_os/flashcard_engine_service.dart';
import 'package:personal_learning_os_client/core/learning_os/revision_planner_service.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_repository.dart';
import 'package:personal_learning_os_client/features/dashboard/presentation/widgets/summary_cards.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('StudentIntelligenceService Real-Data Analytics Tests', () {
    late Database db;
    late StudentIntelligenceService intelligence;
    late MetadataRepository metaRepo;
    late DocumentRepository docRepo;

    setUp(() async {
      db = await databaseFactory.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: DatabaseService.schemaVersion,
          singleInstance: false,
          onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
          onCreate: (d, v) => DatabaseService.createSchemaForTesting(d, v),
        ),
      );
      intelligence = StudentIntelligenceService(db);
      metaRepo = MetadataRepository(db);
      docRepo = DocumentRepository(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('Empty database returns zero readiness and never fabricates statistics', () async {
      final empty = await intelligence.computeSnapshot();
      expect(empty.totalTopics, 0);
      expect(empty.quizAttemptCount, 0);
      expect(empty.totalFlashcards, 0);
      expect(empty.studySecondsToday, 0);
      expect(empty.readiness.hasSufficientData, isFalse);
      expect(empty.readiness.pointEstimate, 0.0);
      expect(empty.readiness.uncertaintyExplanation.toLowerCase(), contains('never guarantee'));
    });

    test('Detects weak topics, repeated mistakes, missing materials, consistency & readiness uncertainty', () async {
      final now = DateTime.now();

      final subj = await metaRepo.findOrCreateSubject(name: 'Deep Learning');
      final unit = await metaRepo.findOrCreateUnit(subjectId: subj.id, name: 'Core Architectures');
      final topicSvm = await metaRepo.findOrCreateTopic(name: 'SVM', unitId: unit.id);
      final topicBackprop = await metaRepo.findOrCreateTopic(name: 'Backpropagation', unitId: unit.id);
      final topicTransformers = await metaRepo.findOrCreateTopic(name: 'Transformers', unitId: unit.id);

      // Indexed docs linked to SVM and Backprop; Transformers has 0 docs
      await docRepo.insertDocument(
        Document(
          id: 'doc-svm',
          title: 'svm.pdf',
          filePath: 'Original_PDFs/svm.pdf',
          addedAt: now,
          indexingStatus: 'indexed',
        ),
      );
      await docRepo.insertDocument(
        Document(
          id: 'doc-bp',
          title: 'backprop.pdf',
          filePath: 'Original_PDFs/backprop.pdf',
          addedAt: now,
          indexingStatus: 'indexed',
        ),
      );
      await metaRepo.linkDocumentToTopic(documentId: 'doc-svm', topicId: topicSvm.id);
      await metaRepo.linkDocumentToTopic(documentId: 'doc-bp', topicId: topicBackprop.id);

      // Topic mastery rows (Backprop weak with 3 mistakes; SVM strong)
      await db.insert('topic_mastery', {
        'id': 'tm-1',
        'topic_id': topicSvm.id,
        'mastery_score': 0.9,
        'quiz_accuracy': 0.92,
        'flashcard_retention': 0.88,
        'mistake_count': 0,
        'last_studied_at': now.millisecondsSinceEpoch,
        'updated_at': now.millisecondsSinceEpoch,
      });
      await db.insert('topic_mastery', {
        'id': 'tm-2',
        'topic_id': topicBackprop.id,
        'mastery_score': 0.35,
        'quiz_accuracy': 0.4,
        'flashcard_retention': 0.3,
        'mistake_count': 3,
        'last_studied_at': now.subtract(const Duration(days: 8)).millisecondsSinceEpoch,
        'updated_at': now.millisecondsSinceEpoch,
      });

      // Quiz attempts
      await db.insert('quizzes', {
        'id': 'q-1',
        'title': 'DL Check',
        'topic_id': topicSvm.id,
        'difficulty': 'medium',
        'created_at': now.millisecondsSinceEpoch,
      });
      await db.insert('quiz_attempts', {
        'id': 'qa-1',
        'quiz_id': 'q-1',
        'score': 0.8,
        'total_questions': 5,
        'answers_json': '{}',
        'completed_at': now.millisecondsSinceEpoch,
      });

      // Flashcards
      final flashEngine = FlashcardEngineService(db);
      final c1 = await flashEngine.createFlashcard(front: 'F1', back: 'B1', topicId: topicSvm.id);
      await flashEngine.reviewFlashcard(c1.id, 5, nowOverride: now);
      final c2 = await flashEngine.createFlashcard(front: 'F2', back: 'B2', topicId: topicBackprop.id);
      await flashEngine.reviewFlashcard(c2.id, 1, nowOverride: now);
      await flashEngine.reviewFlashcard(c2.id, 1, nowOverride: now);

      // Revision plans (1 completed, 1 pending)
      final planner = RevisionPlannerService(db, metaRepo);
      final revDone = await planner.createPlanItem(
        title: 'Revise SVM',
        topicId: topicSvm.id,
        scheduledDate: now,
      );
      await planner.toggleCompleted(revDone.id, true);
      await planner.createPlanItem(
        title: 'Revise Backpropagation',
        topicId: topicBackprop.id,
        scheduledDate: now,
      );

      // Study sessions across 3 days including today (2700s = 45m today)
      final dashRepo = DashboardRepository(db);
      await dashRepo.insertStudySession(
        StudySession(
          id: 's1',
          startTime: now,
          endTime: now.add(const Duration(minutes: 45)),
          durationSeconds: 2700,
          createdAt: now,
        ),
      );
      await dashRepo.insertStudySession(
        StudySession(
          id: 's2',
          startTime: now.subtract(const Duration(days: 1)),
          endTime: now.subtract(const Duration(days: 1)).add(const Duration(minutes: 30)),
          durationSeconds: 1800,
          createdAt: now,
        ),
      );

      final snap = await intelligence.computeSnapshot(nowOverride: now);
      expect(snap.totalTopics, 3);
      expect(snap.syllabusCoverageRate, closeTo(2 / 3, 0.01));
      expect(snap.studySecondsToday, 2700);
      expect(snap.studyConsistencyDays7d, 2);
      expect(snap.revisionCompletionRate, closeTo(0.5, 0.01));

      expect(snap.repeatedMistakeTopics.map((t) => t.topicId), contains(topicBackprop.id));
      expect(snap.weakTopics.map((t) => t.topicId), contains(topicBackprop.id));
      expect(snap.missingMaterialTopics.map((t) => t.topicId), contains(topicTransformers.id));
      expect(snap.insufficientPracticeTopics.map((t) => t.topicId), contains(topicTransformers.id));

      // Recommendations are data-grounded & include weak/repeated/missing items
      expect(
        snap.recommendations.any((r) => r.category == 'repeated_mistakes' && r.topicId == topicBackprop.id),
        isTrue,
      );
      expect(
        snap.recommendations.any((r) => r.category == 'missing_material' && r.topicId == topicTransformers.id),
        isTrue,
      );

      // Exam readiness reports bounded interval + honest uncertainty disclaimer
      expect(snap.readiness.hasSufficientData, isTrue);
      expect(snap.readiness.dataCompleteness, 1.0);
      expect(snap.readiness.lowerBound, lessThan(snap.readiness.pointEstimate));
      expect(snap.readiness.upperBound, greaterThan(snap.readiness.pointEstimate));
      expect(snap.readiness.uncertaintyExplanation.toLowerCase(), contains('never guarantees'));
    });
  });

  testWidgets('ClockCard displays actual study time instead of hardcoded 3h 24m', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 580,
            child: ClockCard(studyTimeTodayLabel: '1h 15m'),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Study Time Today 1h 15m'), findsOneWidget);
    expect(find.text('Study Time Today 3h 24m'), findsNothing);
  });
}
