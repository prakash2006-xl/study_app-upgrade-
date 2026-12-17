import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_learning_os_client/core/automation/automation_action_executor.dart';
import 'package:personal_learning_os_client/core/automation/automation_audit_logger.dart';
import 'package:personal_learning_os_client/core/automation/automation_models.dart';
import 'package:personal_learning_os_client/core/database/database_service.dart';
import 'package:personal_learning_os_client/core/database/document_repository.dart';
import 'package:personal_learning_os_client/core/filesystem/filesystem_service.dart';
import 'package:personal_learning_os_client/core/ingestion/document_ingestion_service.dart';
import 'package:personal_learning_os_client/core/intelligence/student_intelligence_service.dart';
import 'package:personal_learning_os_client/core/learning_os/flashcard_engine_service.dart';
import 'package:personal_learning_os_client/core/learning_os/quiz_engine_service.dart';
import 'package:personal_learning_os_client/core/learning_os/revision_planner_service.dart';
import 'package:personal_learning_os_client/core/metadata/knowledge_manifest_service.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_repository.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_service.dart';
import 'package:personal_learning_os_client/core/rag/local_rag_engine.dart';
import 'package:personal_learning_os_client/core/tutor/local_study_tutor.dart';
import 'package:personal_learning_os_client/features/automation/presentation/automation_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Phase 11 Controlled AI Automation Tests', () {
    late Directory tempDir;
    late Directory exportsDir;
    late Database db;
    late DocumentRepository docRepo;
    late MetadataRepository metaRepo;
    late MetadataService metadataService;
    late DocumentIngestionService ingestionService;
    late AutomationAuditLogger auditLogger;
    late AutomationActionExecutor executor;
    late bool cloudConsent;

    setUp(() async {
      cloudConsent = false;
      tempDir = await Directory.systemTemp.createTemp('study_mastery_phase11_');
      exportsDir = Directory(p.join(tempDir.path, 'Exports'));
      FilesystemService.dataBasePath = tempDir.path;
      FilesystemService.importedFilesPath = p.join(tempDir.path, 'Imported_Files');
      FilesystemService.backupsPath = p.join(tempDir.path, 'Backups');
      FilesystemService.manifestPath = p.join(tempDir.path, 'manifest.json');
      FilesystemService.exportsPath = exportsDir.path;
      await Directory(FilesystemService.importedFilesPath!).create(recursive: true);
      await exportsDir.create(recursive: true);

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
      final manifestService = KnowledgeManifestService(metaRepo);
      metadataService = MetadataService(
        repository: metaRepo,
        manifestService: manifestService,
      );
      ingestionService = DocumentIngestionService(
        db: db,
        docRepo: docRepo,
        metaRepo: metaRepo,
        metadataService: metadataService,
      );
      final ragEngine = LocalRagEngine(db: db, metadataRepository: metaRepo);
      final studyTutor = LocalStudyTutor(
        db: db,
        ragEngine: ragEngine,
        metadataRepository: metaRepo,
      );
      auditLogger = AutomationAuditLogger(db);

      executor = AutomationActionExecutor(
        db: db,
        ragEngine: ragEngine,
        studyTutor: studyTutor,
        quizEngine: QuizEngineService(db),
        flashcardEngine: FlashcardEngineService(db),
        revisionPlanner: RevisionPlannerService(db, metaRepo),
        studentIntelligence: StudentIntelligenceService(db),
        manifestService: manifestService,
        documentRepository: docRepo,
        auditLogger: auditLogger,
        exportsDirOverride: exportsDir,
        isCloudConsentGranted: () => cloudConsent,
      );
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('Executes routine study tools, verifies SQLite state & writes audit logs', () async {
      final notesFile = File(p.join(FilesystemService.importedFilesPath!, 'cell_biology.txt'));
      await notesFile.writeAsString(
        'Chapter 1: Cell Membranes and Osmosis.\n'
        'Osmosis is the passive movement of water molecules across a selectively permeable membrane.\n'
        'Mitochondria generate ATP energy via oxidative phosphorylation in aerobic respiration.',
      );
      final doc = Document(
        id: 'doc-cell-bio',
        title: 'cell_biology.txt',
        filePath: notesFile.path,
        addedAt: DateTime.now(),
      );
      await docRepo.insertDocument(doc);
      final ingested = await ingestionService.ingestDocument(doc, syncManifest: false);
      expect(ingested.success, isTrue);

      // 1. Search documents (routine)
      final searchRes = await executor.execute(
        const AutomationActionRequest(
          toolName: 'search_documents',
          arguments: {'query': 'osmosis'},
        ),
      );
      expect(searchRes.status, AutomationActionStatus.executedVerified);
      expect((searchRes.data['passageCount'] as int) >= 1, isTrue);

      // 2. Generate quiz (routine + DB verified)
      final quizRes = await executor.execute(
        const AutomationActionRequest(
          toolName: 'generate_quiz',
          arguments: {
            'title': 'Osmosis Quiz',
            'difficulty': 'easy',
            'maxQuestions': 3,
          },
        ),
      );
      expect(quizRes.status, AutomationActionStatus.executedVerified);
      expect(quizRes.verification?.passed, isTrue);

      // 3. Generate flashcards (routine + DB verified)
      final cardRes = await executor.execute(
        const AutomationActionRequest(
          toolName: 'generate_flashcards',
          arguments: {'maxCards': 3},
        ),
      );
      expect(cardRes.status, AutomationActionStatus.executedVerified);

      // 4. Create revision plan & summarize chapter & analyze performance
      final planRes = await executor.execute(
        AutomationActionRequest(
          toolName: 'create_revision_plan',
          arguments: {'examDateIso': DateTime.now().add(const Duration(days: 7)).toIso8601String()},
        ),
      );
      expect(planRes.status, AutomationActionStatus.executedVerified);

      final summaryRes = await executor.execute(
        const AutomationActionRequest(
          toolName: 'summarize_chapter',
          arguments: {'query': 'osmosis membrane'},
        ),
      );
      expect(summaryRes.status, AutomationActionStatus.executedVerified);

      final analyticsRes = await executor.execute(
        const AutomationActionRequest(
          toolName: 'analyze_learning_performance',
          arguments: {'includeReadiness': true},
        ),
      );
      expect(analyticsRes.status, AutomationActionStatus.executedVerified);

      final logs = await auditLogger.getRecentLogs(limit: 20);
      expect(logs.length, greaterThanOrEqualTo(6));
      expect(logs.every((l) => l.status == AutomationActionStatus.executedVerified.name), isTrue);
    });

    test('Blocks shell, raw SQL, path traversal, and rejects unapproved sensitive operations', () async {
      final notesFile = File(p.join(FilesystemService.importedFilesPath!, 'keep_me.txt'));
      await notesFile.writeAsString('Important exam notes that must not be deleted silently.');
      const docId = 'doc-keep-me';
      final doc = Document(
        id: docId,
        title: 'keep_me.txt',
        filePath: notesFile.path,
        addedAt: DateTime.now(),
      );
      await docRepo.insertDocument(doc);
      await ingestionService.ingestDocument(doc, syncManifest: false);

      // 1. Forbidden unregistered shell/SQL tools
      final shellRes = await executor.execute(
        const AutomationActionRequest(toolName: 'shell', arguments: {'cmd': 'rm -rf /'}),
      );
      expect(shellRes.status, AutomationActionStatus.blockedForbidden);

      final plannedSql = executor.planner.planPrompt('Execute DROP TABLE documents;');
      final sqlRes = await executor.execute(plannedSql);
      expect(sqlRes.status, AutomationActionStatus.blockedForbidden);

      // 2. SQL injection / path traversal in arguments
      final badExport = await executor.execute(
        const AutomationActionRequest(
          toolName: 'export_private_data',
          arguments: {'exportType': 'analytics', 'filename': '../../etc/passwd'},
        ),
        approvalCallback: (_, _) async => true,
      );
      expect(badExport.status, AutomationActionStatus.blockedForbidden);

      // 3. Delete document WITHOUT approval -> rejected, document stays intact
      final deniedDelete = await executor.execute(
        AutomationActionRequest(
          toolName: 'delete_document',
          arguments: {'documentId': docId},
        ),
        approvalCallback: (_, _) async => false,
      );
      expect(deniedDelete.status, AutomationActionStatus.rejected);
      expect(await docRepo.getDocumentById(docId), isNotNull);

      // 4. External transfer blocked when cloud consent is false even if dialog approved
      final blockedExternal = await executor.execute(
        const AutomationActionRequest(
          toolName: 'send_external_summary',
          arguments: {
            'destinationLabel': 'parent_report',
            'summaryScope': 'progress_only',
          },
        ),
        approvalCallback: (_, _) async => true,
      );
      expect(blockedExternal.status, AutomationActionStatus.rejected);

      // 5. Export WITH explicit approval -> executes & verifies file inside Exports dir
      final approvedExport = await executor.execute(
        const AutomationActionRequest(
          toolName: 'export_private_data',
          arguments: {'exportType': 'analytics', 'filename': 'safe_analytics.json'},
        ),
        approvalCallback: (_, _) async => true,
      );
      expect(approvedExport.status, AutomationActionStatus.executedVerified);
      final exportFile = File(p.join(exportsDir.path, 'safe_analytics.json'));
      expect(await exportFile.exists(), isTrue);
      final decoded = jsonDecode(await exportFile.readAsString()) as Map<String, dynamic>;
      expect(decoded.containsKey('readiness_percent'), isTrue);

      // 6. Delete document WITH explicit approval -> executes & verifies removal
      final approvedDelete = await executor.execute(
        AutomationActionRequest(
          toolName: 'delete_document',
          arguments: {'documentId': docId},
        ),
        approvalCallback: (_, _) async => true,
      );
      expect(approvedDelete.status, AutomationActionStatus.executedVerified);
      expect(await docRepo.getDocumentById(docId), isNull);

      // 7. Audit logger redacts sensitive keys cleanly
      expect(
        AutomationAuditLogger.summarizeArgs({'api_key': 'supersecret', 'query': 'osmosis'}),
        contains('[REDACTED]'),
      );
    });
  });

  testWidgets('AutomationScreen renders policies and audit center cleanly', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          automationAuditLoggerProvider.overrideWith((_) => throw UnimplementedError()),
        ],
        child: const MaterialApp(
          home: AutomationScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('AI Automation & Audit Log'), findsOneWidget);
    expect(find.text('Controlled Action Runner'), findsOneWidget);
    expect(find.text('Registered Tool Policies'), findsOneWidget);
    expect(find.text('Search Imported Documents'), findsOneWidget);
    expect(find.text('Delete Imported Document'), findsOneWidget);
  });
}
