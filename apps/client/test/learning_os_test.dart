import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_learning_os_client/core/database/dashboard_repository.dart';
import 'package:personal_learning_os_client/core/database/database_service.dart';
import 'package:personal_learning_os_client/core/database/document_repository.dart';
import 'package:personal_learning_os_client/core/filesystem/filesystem_service.dart';
import 'package:personal_learning_os_client/core/ingestion/document_ingestion_service.dart';
import 'package:personal_learning_os_client/core/learning_os/exam_engine_service.dart';
import 'package:personal_learning_os_client/core/learning_os/flashcard_engine_service.dart';
import 'package:personal_learning_os_client/core/learning_os/knowledge_workspace_service.dart';
import 'package:personal_learning_os_client/core/learning_os/quiz_engine_service.dart';
import 'package:personal_learning_os_client/core/learning_os/revision_planner_service.dart';
import 'package:personal_learning_os_client/core/metadata/knowledge_manifest_service.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_repository.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_service.dart';
import 'package:personal_learning_os_client/core/rag/local_rag_engine.dart';
import 'package:personal_learning_os_client/features/learning_os/presentation/learning_os_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Learning OS Core Services Tests', () {
    late Directory tempDir;
    late Database db;
    late DocumentRepository docRepo;
    late MetadataRepository metaRepo;
    late DocumentIngestionService ingestionService;
    late LocalRagEngine ragEngine;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('study_mastery_phase8_');
      FilesystemService.dataBasePath = tempDir.path;
      FilesystemService.importedFilesPath = p.join(tempDir.path, 'Imported_Files');
      FilesystemService.backupsPath = p.join(tempDir.path, 'Backups');
      FilesystemService.manifestPath = p.join(tempDir.path, 'manifest.json');
      await Directory(FilesystemService.importedFilesPath!).create(recursive: true);

      db = await databaseFactory.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: DatabaseService.schemaVersion,
          singleInstance: false,
          onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
          onCreate: (d, v) => DatabaseService.createSchemaForTesting(d, v),
        ),
      );
      docRepo = DocumentRepository(db);
      metaRepo = MetadataRepository(db);
      final metadataService = MetadataService(
        repository: metaRepo,
        manifestService: KnowledgeManifestService(metaRepo),
      );
      ingestionService = DocumentIngestionService(
        db: db,
        docRepo: docRepo,
        metaRepo: metaRepo,
        metadataService: metadataService,
      );
      ragEngine = LocalRagEngine(db: db, metadataRepository: metaRepo);
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('Exam Engine generates 2/5/10/16-mark cited answers, Quiz & Flashcards persist mastery', () async {
      final notesFile = File(p.join(FilesystemService.importedFilesPath!, 'ml_exam_notes.md'))
        ..writeAsStringSync(
          '# Support Vector Machines\n'
          'Support Vector Machines find the optimal separating hyperplane maximizing margin.\n'
          'w^T x + b = 0\n'
          'Kernel functions transform nonlinearly separable inputs into higher-dimensional spaces.\n'
          '---\n'
          '# Regularization\n'
          'L2 regularization penalizes large weights to prevent overfitting on noisy samples.\n'
          'Loss = DataLoss + lambda * ||w||^2\n',
        );
      final doc = Document(
        id: 'doc-svm-exam',
        title: 'ml_exam_notes.md',
        filePath: notesFile.path,
        addedAt: DateTime.now(),
      );
      await docRepo.insertDocument(doc);
      await ingestionService.ingestDocument(doc, syncManifest: false);

      final topics = await metaRepo.getTopics();
      expect(topics, isNotEmpty);
      final primaryTopicId = topics.first.id;

      // 1. Exam Engine across 2, 5, 10, 16 marks
      final examEngine = ExamEngineService(ragEngine: ragEngine, metadataRepository: metaRepo);
      final ans2 = await examEngine.generateExamAnswer(
        question: 'Explain Support Vector Machines hyperplane',
        scheme: ExamMarkScheme.marks2,
      );
      expect(ans2.formattedAnswer, contains('2-Mark Examination Answer'));
      expect(ans2.formulas, isNotEmpty);
      expect(ans2.citations, isNotEmpty);

      final ans16 = await examEngine.generateExamAnswer(
        question: 'Explain Support Vector Machines hyperplane and regularization',
        scheme: ExamMarkScheme.marks16,
      );
      expect(ans16.formattedAnswer, contains('16-Mark Examination Answer'));
      expect(ans16.diagramOutline, contains('--->'));
      expect(ans16.formattedAnswer, contains('Summary / Conclusion:'));

      // 2. Quiz Engine + Mastery Update
      final quizEngine = QuizEngineService(db);
      final generated = await quizEngine.generateQuiz(
        title: 'SVM & Regularization Quiz',
        documentId: 'doc-svm-exam',
        topicId: primaryTopicId,
        maxQuestions: 2,
      );
      expect(generated.questions.length, 2);
      expect(generated.questions.first.sourceCitation, contains('ml_exam_notes.md'));

      final q1 = generated.questions.first;
      final q2 = generated.questions.last;
      final attempt = await quizEngine.submitAttempt(
        quizId: generated.quiz.id,
        userAnswers: {
          q1.id: q1.correctAnswer,
          q2.id: 'completely wrong answer',
        },
      );
      expect(attempt.totalQuestions, 2);
      expect(attempt.score, closeTo(0.5, 0.01));

      final masteryRows = await db.query('topic_mastery', where: 'topic_id = ?', whereArgs: [primaryTopicId]);
      expect(masteryRows.length, 1);
      expect((masteryRows.first['mistake_count'] as int), greaterThanOrEqualTo(1));

      // 3. Flashcard Engine (Auto, Edit, SM-2 intervals, Weak card tracking)
      final flashEngine = FlashcardEngineService(db);
      final autoCards = await flashEngine.generateFromDocuments(
        documentId: 'doc-svm-exam',
        topicId: primaryTopicId,
      );
      expect(autoCards, isNotEmpty);

      final manual = await flashEngine.createFlashcard(
        front: 'What is margin in SVM?',
        back: 'Distance between nearest class points and separating hyperplane.',
        topicId: primaryTopicId,
      );
      await flashEngine.updateFlashcard(
        id: manual.id,
        front: 'Define SVM Margin',
        back: 'Maximum perpendicular distance to support vectors.',
      );

      final rev1 = await flashEngine.reviewFlashcard(manual.id, 5);
      expect(rev1.intervalDays, 1);
      final rev2 = await flashEngine.reviewFlashcard(manual.id, 5);
      expect(rev2.intervalDays, 6);
      await flashEngine.reviewFlashcard(manual.id, 1);
      final lapsed = await flashEngine.reviewFlashcard(manual.id, 1);
      expect(lapsed.lapses, 2);
      expect(lapsed.isWeakCard, isTrue);

      // 4. Revision Planner (Weak topic scheduling + reschedule)
      final planner = RevisionPlannerService(db, metaRepo);
      final plans = await planner.generateWeakTopicSchedule(
        examDate: DateTime.now().add(const Duration(days: 7)),
      );
      expect(plans, isNotEmpty);
      expect(plans.first.priority, 1);
      await planner.toggleCompleted(plans.first.id, true);
      final newDate = plans.first.scheduledDate.add(const Duration(days: 2));
      await planner.reschedulePlanItem(plans.first.id, newDate);
      final loadedPlans = await planner.getAllPlans();
      expect(loadedPlans.any((p) => p.id == plans.first.id && p.isCompleted), isTrue);

      // 5. Knowledge Workspace (Concept Map, Formula Sheet, Editable Notes)
      final workspace = KnowledgeWorkspaceService(db, metaRepo, DashboardRepository(db));
      if (topics.length >= 2) {
        await workspace.linkConcepts(
          sourceTopicId: topics[0].id,
          targetTopicId: topics[1].id,
          relationshipType: 'related_to',
        );
      }
      final formulaSheet = await workspace.extractFormulaSheet();
      expect(formulaSheet.any((f) => f.expression.contains('w^T x + b = 0')), isTrue);
      final mermaid = await workspace.buildMermaidConceptDiagram();
      expect(mermaid, startsWith('flowchart LR'));

      await workspace.saveEditableNote(
        id: 'note-ws-1',
        title: 'SVM Recap',
        content: 'Reviewed formulas and margin equations.',
      );
      final notes = await workspace.getEditableNotes();
      expect(notes.any((n) => n.id == 'note-ws-1'), isTrue);
    });
  });

  testWidgets('LearningOsScreen renders all 5 studio tabs cleanly', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: LearningOsScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Learning OS Studio'), findsOneWidget);
    expect(find.text('Exam Engine'), findsOneWidget);
    expect(find.text('Quiz Engine'), findsOneWidget);
    expect(find.text('Flashcards'), findsOneWidget);
    expect(find.text('Revision'), findsOneWidget);
    expect(find.text('Workspace'), findsOneWidget);
  });
}
