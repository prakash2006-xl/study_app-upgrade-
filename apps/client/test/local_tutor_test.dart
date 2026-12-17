import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_learning_os_client/core/database/database_service.dart';
import 'package:personal_learning_os_client/core/database/document_repository.dart';
import 'package:personal_learning_os_client/core/filesystem/filesystem_service.dart';
import 'package:personal_learning_os_client/core/ingestion/document_ingestion_service.dart';
import 'package:personal_learning_os_client/core/metadata/knowledge_manifest_service.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_repository.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_service.dart';
import 'package:personal_learning_os_client/core/rag/local_rag_engine.dart';
import 'package:personal_learning_os_client/core/tutor/local_study_tutor.dart';
import 'package:personal_learning_os_client/core/tutor/math_reasoning_helper.dart';
import 'package:personal_learning_os_client/core/tutor/tutor_benchmark_evaluator.dart';
import 'package:personal_learning_os_client/core/tutor/tutor_models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  late DocumentRepository docRepo;
  late MetadataRepository metaRepo;
  late DocumentIngestionService ingestionService;
  late LocalStudyTutor tutor;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('study_mastery_phase7_');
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
    final ragEngine = LocalRagEngine(db: db, metadataRepository: metaRepo);
    tutor = LocalStudyTutor(
      db: db,
      ragEngine: ragEngine,
      metadataRepository: metaRepo,
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('MathReasoningHelper solves arithmetic, algebra, quadratics, derivatives & flags out-of-scope', () {
    final linear = MathReasoningHelper.solve('Solve 2x + 5 = 15');
    expect(linear.solved, isTrue);
    expect(linear.summary, 'x = 5');
    expect(linear.steps.length, greaterThanOrEqualTo(3));

    final quad = MathReasoningHelper.solve('x^2 - 5x + 6 = 0');
    expect(quad.solved, isTrue);
    expect(quad.summary, contains('3'));
    expect(quad.summary, contains('2'));

    final deriv = MathReasoningHelper.solve('derivative of 3x^2 + 4x - 5');
    expect(deriv.solved, isTrue);
    expect(deriv.summary, contains('6x + 4'));

    final pct = MathReasoningHelper.solve('15% of 200');
    expect(pct.solved, isTrue);
    expect(pct.summary, contains('30'));

    final arith = MathReasoningHelper.solve('(12 + 8) * 3 / 2');
    expect(arith.solved, isTrue);
    expect(arith.summary, contains('30'));

    final advanced = MathReasoningHelper.solve('Prove that every triple integral satisfies contour integral Galois symmetry for all n');
    expect(advanced.solved, isFalse);
    expect(advanced.exceedsLocalMathScope, isTrue);
  });

  test('Offline tutor modes, follow-up persistence, grading, and honest escalation', () async {
    final mlFile = File(p.join(FilesystemService.importedFilesPath!, 'ml_curriculum.md'))
      ..writeAsStringSync(
        '# Backpropagation & Gradient Descent\n'
        'Backpropagation computes parameter gradients through neural layers using the chain rule.\n'
        'Gradient descent updates network weights iteratively to minimize loss.\n',
      );
    final mlDoc = Document(
      id: 'doc-ml',
      title: 'ml_curriculum.md',
      filePath: mlFile.path,
      addedAt: DateTime.now(),
    );
    await docRepo.insertDocument(mlDoc);
    await ingestionService.ingestDocument(mlDoc, syncManifest: false);

    // Turn 1: Explanation
    final turn1 = await tutor.respond(query: 'Explain backpropagation and gradient descent');
    expect(turn1.isSupportedInMaterials, isTrue);
    expect(turn1.citations, isNotEmpty);

    // Turn 2: Short follow-up in same conversation
    final turn2 = await tutor.respond(
      query: 'make flashcards from that',
      conversationId: turn1.conversationId,
    );
    expect(turn2.taskMode, TutorTaskMode.flashcards);
    expect(turn2.flashcards, isNotEmpty);
    expect(turn2.flashcards.first.citation, contains('ml_curriculum.md'));

    final history = await tutor.getConversationHistory(turn1.conversationId);
    expect(history.length, 4); // 2 user + 2 tutor turns

    // Exam answers, summary, and quiz
    final summary = await tutor.respond(
      query: 'Summarize backpropagation',
      explicitMode: TutorTaskMode.chapterSummary,
    );
    expect(summary.answerText, contains('Chapter / Section Summary'));

    final exam5 = await tutor.respond(
      query: '5-mark answer on backpropagation',
      explicitMode: TutorTaskMode.mediumExamAnswer,
    );
    expect(exam5.answerText, contains('5-Mark Exam Answer'));

    final quiz = await tutor.respond(
      query: 'Quiz me on gradient descent',
      explicitMode: TutorTaskMode.quiz,
    );
    expect(quiz.quizQuestions, isNotEmpty);

    // Student answer grading
    final grade = await tutor.gradeStudentAnswer(
      question: 'What does backpropagation do?',
      studentAnswer: 'Backpropagation uses the chain rule to compute parameter gradients across neural layers.',
    );
    expect(grade.scoreFraction, greaterThan(0.4));
    expect(grade.citations, isNotEmpty);

    // Out-of-scope math triggers honest limitation + escalation offer
    final hardMath = await tutor.respond(
      query: 'Solve partial differential Navier Stokes proof for all boundary conditions',
      explicitMode: TutorTaskMode.stepByStepMath,
    );
    expect(hardMath.exceedsLocalCapability, isTrue);
    expect(hardMath.offerCloudEscalation, isTrue);
  });

  test('Controlled 6-category educational benchmark achieves zero hallucinations', () async {
    final physicsFile = File(p.join(FilesystemService.importedFilesPath!, 'physics_ch1.md'))
      ..writeAsStringSync(
        '# Newton Laws of Motion\n'
        'Newton second law states that force equals mass times acceleration (F = m * a).\n',
      );
    final aiFile = File(p.join(FilesystemService.importedFilesPath!, 'ai_foundations.md'))
      ..writeAsStringSync(
        '# Supervised vs Unsupervised Learning\n'
        'Supervised learning trains on labeled input-output pairs, whereas unsupervised learning discovers hidden clusters without labels.\n'
        '# Gradient Descent & Backpropagation\n'
        'Gradient descent updates weights by moving opposite the loss gradient computed by backpropagation.\n',
      );

    final d1 = Document(id: 'b-phy', title: 'physics_ch1.md', filePath: physicsFile.path, addedAt: DateTime.now());
    final d2 = Document(id: 'b-ai', title: 'ai_foundations.md', filePath: aiFile.path, addedAt: DateTime.now());
    await docRepo.insertDocument(d1);
    await docRepo.insertDocument(d2);
    await ingestionService.ingestDocument(d1, syncManifest: false);
    await ingestionService.ingestDocument(d2, syncManifest: false);

    final report = await TutorBenchmarkEvaluator.evaluateCorpus(tutor);
    expect(report.cases.length, 6);
    expect(report.correctnessRate, 1.0);
    expect(report.citationAccuracyRate, 1.0);
    expect(report.hallucinationRate, 0.0);
  });
}
