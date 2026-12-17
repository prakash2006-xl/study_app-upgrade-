import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_learning_os_client/core/database/database_service.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Phase 1 SQLite v4 -> v5 Additive Migration & Recovery Tests', () {
    late Directory tempDir;
    late String dbPath;
    late String backupDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('study_mastery_mig_');
      dbPath = p.join(tempDir.path, 'database.sqlite');
      backupDir = p.join(tempDir.path, 'Backups');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('v4 -> v5 migration backs up DB, preserves all v4 rows, adds v5 tables/columns, and passes integrity_check', () async {
      // 1. Create and populate a real SQLite v4 database on disk
      final v4Db = await databaseFactory.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 4,
          singleInstance: false,
          onCreate: (db, version) => DatabaseService.createV4SchemaForTesting(db),
        ),
      );

      final now = DateTime.now().millisecondsSinceEpoch;
      await v4Db.insert('folders', {
        'id': 'fld_1',
        'name': 'Biology',
        'parent_id': null,
        'created_at': now,
      });
      await v4Db.insert('documents', {
        'id': 'doc_1',
        'title': 'Cell Biology.pdf',
        'file_path': '/private/Original_PDFs/cell.pdf',
        'folder_id': 'fld_1',
        'added_at': now,
        'last_opened_at': now,
      });
      await v4Db.insert('annotations', {
        'id': 'ann_1',
        'document_id': 'doc_1',
        'page': 1,
        'type': 'pen',
        'geometry': '{"points":[{"x":1,"y":2}],"color":4278190080,"size":4.0,"tool":0}',
        'content': null,
        'created_at': now,
      });
      await v4Db.insert('tasks', {
        'id': 'tsk_1',
        'title': 'Revise mitosis',
        'is_completed': 0,
        'due_date': now,
        'created_at': now,
        'category': 'Exam Prep',
        'priority': 'High',
      });
      await v4Db.insert('study_sessions', {
        'id': 'ses_1',
        'start_time': now - 1800000,
        'end_time': now,
        'duration_seconds': 1800,
        'created_at': now,
      });
      await v4Db.insert('device_activity', {
        'id': 'dev_1',
        'device_id': 'dev_1',
        'device_model': 'Test Tablet',
        'os_version': 'Android 14',
        'last_sync_timestamp': now,
        'is_monitoring_active': 1,
      });
      await v4Db.close();

      // 2. Run pre-migration backup check & open at v5
      final backupPath = await DatabaseService.backupDatabaseIfUpgradeNeeded(
        dbPath,
        targetVersion: 5,
        backupDirPath: backupDir,
      );
      expect(backupPath, isNotNull);
      expect(await File(backupPath!).exists(), isTrue);

      final v5Db = await databaseFactory.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 5,
          singleInstance: false,
          onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
          onCreate: (db, version) => DatabaseService.createSchemaForTesting(db, version),
          onUpgrade: (db, oldV, newV) => DatabaseService.upgradeSchemaForTesting(db, oldV, newV),
        ),
      );

      // 3. Verify all pre-existing v4 rows survived untouched
      expect((await v5Db.query('folders')).single['id'], 'fld_1');
      final doc = (await v5Db.query('documents')).single;
      expect(doc['id'], 'doc_1');
      expect(doc['title'], 'Cell Biology.pdf');
      expect(doc['extraction_status'], 'pending');
      expect((await v5Db.query('annotations')).single['id'], 'ann_1');
      expect((await v5Db.query('tasks')).single['title'], 'Revise mitosis');
      expect((await v5Db.query('study_sessions')).single['duration_seconds'], 1800);
      expect((await v5Db.query('device_activity')).single['device_model'], 'Test Tablet');

      // 4. Verify all new v5 tables exist
      final tablesResult = await v5Db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
      );
      final tableNames = tablesResult.map((r) => r['name'] as String).toSet();

      for (final expected in [
        'subjects',
        'units',
        'topics',
        'document_topics',
        'document_chunks',
        'embeddings',
        'classification_results',
        'document_versions',
        'document_permissions',
        'ingestion_jobs',
        'knowledge_relationships',
        'model_registry',
        'ai_usage',
        'action_logs',
        'student_memory',
        'conversations',
        'messages',
        'quizzes',
        'quiz_questions',
        'quiz_attempts',
        'flashcards',
        'revision_plans',
        'topic_mastery',
      ]) {
        expect(tableNames.contains(expected), isTrue, reason: 'Missing table $expected');
      }

      // 5. Verify integrity_check & FTS5 search if available
      expect(await DatabaseService.verifyIntegrity(v5Db), isTrue);

      if (tableNames.contains('document_index')) {
        await v5Db.insert('document_index', {
          'chunk_id': 'chk_1',
          'document_id': 'doc_1',
          'title': 'Cell Biology',
          'heading': 'Mitosis',
          'content': 'Mitosis is the division of a eukaryotic cell nucleus.',
        });
        final hits = await v5Db.rawQuery(
          "SELECT chunk_id FROM document_index WHERE document_index MATCH 'eukaryotic'",
        );
        expect(hits.length, 1);
        expect(hits.first['chunk_id'], 'chk_1');
      }

      await v5Db.close();

      // 6. Verify backup restore recovers the v4 file cleanly
      final restored = await DatabaseService.restoreDatabaseFromBackup(backupPath, dbPath);
      expect(restored, isTrue);
      final versionAfterRestore = await DatabaseService.readSqliteUserVersion(File(dbPath));
      expect(versionAfterRestore, 4);
    });
  });
}
