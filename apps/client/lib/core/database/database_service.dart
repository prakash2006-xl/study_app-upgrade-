import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import '../filesystem/filesystem_service.dart';

class DatabaseService {
  static const int schemaVersion = 5;
  static Database? _database;

  static Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB();
    return _database!;
  }

  @visibleForTesting
  static set testDatabase(Database? db) {
    _database = db;
  }

  static Future<Database> _initDB() async {
    if (kIsWeb) {
      databaseFactory = databaseFactoryFfiWeb;
      return await databaseFactory.openDatabase(
        'database.sqlite',
        options: OpenDatabaseOptions(
          version: schemaVersion,
          onConfigure: _onConfigure,
          onCreate: _createSchema,
          onUpgrade: _upgradeSchema,
        ),
      );
    }

    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final basePath = FilesystemService.appDocDir?.path ?? Directory.systemTemp.path;
    final dataDir = Directory(p.join(basePath, 'LearningOS_Data'));
    if (!await dataDir.exists()) {
      await dataDir.create(recursive: true);
    }
    final dbPath = p.join(dataDir.path, 'database.sqlite');

    await backupDatabaseIfUpgradeNeeded(
      dbPath,
      targetVersion: schemaVersion,
      backupDirPath: FilesystemService.backupsPath ?? p.join(dataDir.path, 'Backups'),
    );

    return await openDatabase(
      dbPath,
      version: schemaVersion,
      onConfigure: _onConfigure,
      onCreate: _createSchema,
      onUpgrade: _upgradeSchema,
    );
  }

  static Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  /// Reads the SQLite `user_version` integer stored at bytes 60..63 of [dbPath]
  /// without opening a database connection, and creates a backup if an upgrade
  /// will occur.
  static Future<String?> backupDatabaseIfUpgradeNeeded(
    String dbPath, {
    required int targetVersion,
    String? backupDirPath,
  }) async {
    if (kIsWeb) return null;
    final dbFile = File(dbPath);
    if (!await dbFile.exists()) return null;

    final currentVersion = await readSqliteUserVersion(dbFile);
    if (currentVersion <= 0 || currentVersion >= targetVersion) {
      return null;
    }

    return backupDatabaseFile(
      dbPath,
      versionTag: 'v$currentVersion',
      backupDirPath: backupDirPath,
    );
  }

  /// Reads SQLite header offset 60 (4-byte big-endian `user_version`).
  static Future<int> readSqliteUserVersion(File dbFile) async {
    try {
      final length = await dbFile.length();
      if (length < 64) return 0;
      final raf = await dbFile.open(mode: FileMode.read);
      try {
        await raf.setPosition(60);
        final bytes = await raf.read(4);
        if (bytes.length < 4) return 0;
        return (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
      } finally {
        await raf.close();
      }
    } catch (_) {
      return 0;
    }
  }

  /// Copies [dbPath] (and optional `-wal`/`-shm` sidecars) atomically to a
  /// timestamped backup file in [backupDirPath].
  static Future<String?> backupDatabaseFile(
    String dbPath, {
    String versionTag = 'manual',
    String? backupDirPath,
  }) async {
    if (kIsWeb) return null;
    final dbFile = File(dbPath);
    if (!await dbFile.exists()) return null;

    final resolvedBackupDir = backupDirPath ??
        FilesystemService.backupsPath ??
        p.join(p.dirname(dbPath), 'Backups');
    final dir = Directory(resolvedBackupDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final ts = DateTime.now().millisecondsSinceEpoch;
    final destPath = p.join(resolvedBackupDir, 'database_${versionTag}_$ts.sqlite');
    final tempDest = File('$destPath.tmp');
    await dbFile.copy(tempDest.path);
    await tempDest.rename(destPath);

    for (final suffix in ['-wal', '-shm']) {
      final sidecar = File('$dbPath$suffix');
      if (await sidecar.exists()) {
        await sidecar.copy('$destPath$suffix');
      }
    }

    await _pruneOldBackups(dir, keepCount: 5);
    return destPath;
  }

  /// Restores [backupFilePath] safely onto [targetDbPath] via temp-file swap.
  static Future<bool> restoreDatabaseFromBackup(
    String backupFilePath,
    String targetDbPath,
  ) async {
    if (kIsWeb) return false;
    final backupFile = File(backupFilePath);
    if (!await backupFile.exists()) return false;

    final targetDir = Directory(p.dirname(targetDbPath));
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final tempRestore = File('$targetDbPath.restore.tmp');
    await backupFile.copy(tempRestore.path);
    final targetFile = File(targetDbPath);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tempRestore.rename(targetDbPath);
    return true;
  }

  static Future<void> _pruneOldBackups(Directory dir, {int keepCount = 5}) async {
    try {
      final backups = await dir
          .list()
          .where((e) => e is File && e.path.endsWith('.sqlite'))
          .cast<File>()
          .toList();
      backups.sort((a, b) => b.path.compareTo(a.path));
      for (int i = keepCount; i < backups.length; i++) {
        await backups[i].delete();
      }
    } catch (_) {}
  }

  static Future<bool> verifyIntegrity(Database db) async {
    final rows = await db.rawQuery('PRAGMA integrity_check');
    if (rows.isEmpty) return false;
    final value = rows.first.values.first?.toString().toLowerCase();
    return value == 'ok';
  }

  @visibleForTesting
  static Future<void> createSchemaForTesting(Database db, int version) =>
      _createSchema(db, version);

  @visibleForTesting
  static Future<void> createV4SchemaForTesting(Database db) async {
    await _createV4CoreTables(db);
    await _createFamilyInsightsTables(db);
  }

  @visibleForTesting
  static Future<void> upgradeSchemaForTesting(Database db, int oldVersion, int newVersion) =>
      _upgradeSchema(db, oldVersion, newVersion);

  static Future<void> _createSchema(Database db, int version) async {
    await _createV4CoreTables(db);
    await _createFamilyInsightsTables(db);
    if (version >= 5) {
      await _applyV5Extensions(db);
    }
  }

  static Future<void> _createV4CoreTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS folders (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        parent_id TEXT,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS documents (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        file_path TEXT NOT NULL,
        folder_id TEXT,
        added_at INTEGER NOT NULL,
        last_opened_at INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS annotations (
        id TEXT PRIMARY KEY,
        document_id TEXT NOT NULL,
        page INTEGER NOT NULL,
        type TEXT NOT NULL,
        geometry TEXT,
        content TEXT,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS tasks (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        is_completed INTEGER NOT NULL DEFAULT 0,
        due_date INTEGER,
        created_at INTEGER NOT NULL,
        category TEXT DEFAULT 'General',
        priority TEXT DEFAULT 'Medium'
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS alarms (
        id TEXT PRIMARY KEY,
        label TEXT NOT NULL,
        time_milliseconds INTEGER NOT NULL,
        is_enabled INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS study_sessions (
        id TEXT PRIMARY KEY,
        start_time INTEGER NOT NULL,
        end_time INTEGER NOT NULL,
        duration_seconds INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS schedule_items (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        scheduled_time INTEGER NOT NULL,
        is_completed INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS quick_notes (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS activity_logs (
        id TEXT PRIMARY KEY,
        description TEXT NOT NULL,
        icon_type TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
  }

  static Future<void> _createFamilyInsightsTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS device_activity (
        id TEXT PRIMARY KEY,
        device_id TEXT NOT NULL UNIQUE,
        device_model TEXT,
        os_version TEXT,
        last_sync_timestamp INTEGER NOT NULL,
        is_monitoring_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_usage_events (
        id TEXT PRIMARY KEY,
        device_id TEXT NOT NULL,
        package_name TEXT NOT NULL,
        app_name TEXT,
        event_type TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        duration_ms INTEGER DEFAULT 0,
        UNIQUE(device_id, package_name, timestamp, event_type) ON CONFLICT IGNORE
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_app_usage_events_ts ON app_usage_events(timestamp)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_app_usage_events_pkg ON app_usage_events(package_name)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_app_usage_events_dev ON app_usage_events(device_id)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS screen_activity (
        id TEXT PRIMARY KEY,
        device_id TEXT NOT NULL,
        event_type TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        UNIQUE(device_id, timestamp, event_type) ON CONFLICT IGNORE
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_screen_activity_ts ON screen_activity(timestamp)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_screen_activity_dev ON screen_activity(device_id)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS notification_metadata (
        id TEXT PRIMARY KEY,
        device_id TEXT NOT NULL,
        package_name TEXT NOT NULL,
        app_name TEXT,
        category TEXT,
        timestamp INTEGER NOT NULL,
        UNIQUE(device_id, package_name, timestamp) ON CONFLICT IGNORE
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_notification_metadata_ts ON notification_metadata(timestamp)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_notification_metadata_pkg ON notification_metadata(package_name)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_notification_metadata_dev ON notification_metadata(device_id)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS battery_history (
        id TEXT PRIMARY KEY,
        device_id TEXT NOT NULL,
        battery_level INTEGER NOT NULL,
        charging_status TEXT NOT NULL,
        plugged_type TEXT,
        timestamp INTEGER NOT NULL,
        UNIQUE(device_id, timestamp) ON CONFLICT IGNORE
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_battery_history_ts ON battery_history(timestamp)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_battery_history_dev ON battery_history(device_id)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS network_usage (
        id TEXT PRIMARY KEY,
        device_id TEXT NOT NULL,
        network_type TEXT NOT NULL,
        package_name TEXT,
        rx_bytes INTEGER NOT NULL,
        tx_bytes INTEGER NOT NULL,
        start_time INTEGER NOT NULL,
        end_time INTEGER NOT NULL,
        timestamp INTEGER NOT NULL,
        UNIQUE(device_id, network_type, package_name, start_time, end_time) ON CONFLICT IGNORE
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_network_usage_ts ON network_usage(timestamp)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_network_usage_dev ON network_usage(device_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_network_usage_pkg ON network_usage(package_name)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS location_history (
        id TEXT PRIMARY KEY,
        device_id TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        accuracy REAL,
        timestamp INTEGER NOT NULL,
        UNIQUE(device_id, timestamp) ON CONFLICT IGNORE
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_location_history_ts ON location_history(timestamp)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_location_history_dev ON location_history(device_id)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_activity_reports (
        id TEXT PRIMARY KEY,
        device_id TEXT NOT NULL,
        date TEXT NOT NULL,
        total_screen_time_seconds INTEGER NOT NULL,
        total_notifications_count INTEGER NOT NULL,
        total_wifi_bytes INTEGER NOT NULL,
        total_mobile_bytes INTEGER NOT NULL,
        top_apps_json TEXT,
        generated_at INTEGER NOT NULL,
        UNIQUE(device_id, date) ON CONFLICT REPLACE
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_daily_activity_reports_date ON daily_activity_reports(date)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_daily_activity_reports_dev ON daily_activity_reports(device_id)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS monitoring_permissions (
        id TEXT PRIMARY KEY,
        permission_key TEXT NOT NULL UNIQUE,
        is_granted INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_monitoring_permissions_key ON monitoring_permissions(permission_key)');
  }

  static Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    final exists = columns.any((row) => row['name'] == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  static Future<void> _applyV5Extensions(Database db) async {
    // 1. Additive extensions to existing core tables
    await _addColumnIfMissing(db, 'documents', 'file_type', 'TEXT');
    await _addColumnIfMissing(db, 'documents', 'content_hash', 'TEXT');
    await _addColumnIfMissing(db, 'documents', 'relative_path', 'TEXT');
    await _addColumnIfMissing(db, 'documents', 'page_count', 'INTEGER NOT NULL DEFAULT 0');
    await _addColumnIfMissing(db, 'documents', 'extraction_status', "TEXT NOT NULL DEFAULT 'pending'");
    await _addColumnIfMissing(db, 'documents', 'indexing_status', "TEXT NOT NULL DEFAULT 'pending'");
    await _addColumnIfMissing(db, 'documents', 'updated_at', 'INTEGER');

    await _addColumnIfMissing(db, 'tasks', 'topic_id', 'TEXT');
    await _addColumnIfMissing(db, 'tasks', 'document_id', 'TEXT');
    await _addColumnIfMissing(db, 'tasks', 'estimated_minutes', 'INTEGER NOT NULL DEFAULT 0');

    await _addColumnIfMissing(db, 'study_sessions', 'subject_id', 'TEXT');
    await _addColumnIfMissing(db, 'study_sessions', 'topic_id', 'TEXT');
    await _addColumnIfMissing(db, 'study_sessions', 'document_id', 'TEXT');
    await _addColumnIfMissing(db, 'study_sessions', 'pages_covered', 'INTEGER NOT NULL DEFAULT 0');
    await _addColumnIfMissing(db, 'study_sessions', 'interruptions', 'INTEGER NOT NULL DEFAULT 0');

    // 2. Knowledge Hierarchy
    await db.execute('''
      CREATE TABLE IF NOT EXISTS subjects (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT,
        color_hex TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS units (
        id TEXT PRIMARY KEY,
        subject_id TEXT NOT NULL,
        name TEXT NOT NULL,
        order_index INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (subject_id) REFERENCES subjects (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS topics (
        id TEXT PRIMARY KEY,
        unit_id TEXT,
        parent_topic_id TEXT,
        name TEXT NOT NULL,
        summary TEXT,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (unit_id) REFERENCES units (id) ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS document_topics (
        id TEXT PRIMARY KEY,
        document_id TEXT NOT NULL,
        topic_id TEXT NOT NULL,
        confidence REAL NOT NULL DEFAULT 1.0,
        is_user_confirmed INTEGER NOT NULL DEFAULT 0,
        source TEXT NOT NULL DEFAULT 'auto',
        created_at INTEGER NOT NULL,
        UNIQUE(document_id, topic_id),
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE,
        FOREIGN KEY (topic_id) REFERENCES topics (id) ON DELETE CASCADE
      )
    ''');

    // 3. Document Intelligence & Retrieval
    await db.execute('''
      CREATE TABLE IF NOT EXISTS document_chunks (
        id TEXT PRIMARY KEY,
        document_id TEXT NOT NULL,
        page_number INTEGER NOT NULL DEFAULT 1,
        chunk_index INTEGER NOT NULL,
        heading TEXT,
        content TEXT NOT NULL,
        token_estimate INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_document_chunks_doc_page ON document_chunks(document_id, page_number)');

    // FTS5 virtual table (gracefully skipped if platform SQLite build lacks FTS5)
    try {
      await db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS document_index USING fts5(
          chunk_id UNINDEXED,
          document_id UNINDEXED,
          title,
          heading,
          content
        )
      ''');
    } catch (e) {
      debugPrint('FTS5 virtual table unavailable on this SQLite runtime: $e');
    }

    await db.execute('''
      CREATE TABLE IF NOT EXISTS embeddings (
        id TEXT PRIMARY KEY,
        chunk_id TEXT NOT NULL,
        model_id TEXT NOT NULL,
        dimensions INTEGER NOT NULL,
        vector_blob BLOB NOT NULL,
        created_at INTEGER NOT NULL,
        UNIQUE(chunk_id, model_id),
        FOREIGN KEY (chunk_id) REFERENCES document_chunks (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS classification_results (
        id TEXT PRIMARY KEY,
        document_id TEXT NOT NULL,
        predicted_subject TEXT,
        predicted_unit TEXT,
        predicted_topics_json TEXT,
        keywords_json TEXT,
        doc_type TEXT,
        confidence REAL NOT NULL DEFAULT 0.0,
        status TEXT NOT NULL DEFAULT 'pending_review',
        created_at INTEGER NOT NULL,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS document_versions (
        id TEXT PRIMARY KEY,
        document_id TEXT NOT NULL,
        version_number INTEGER NOT NULL,
        content_hash TEXT NOT NULL,
        relative_path TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS document_permissions (
        id TEXT PRIMARY KEY,
        document_id TEXT NOT NULL UNIQUE,
        allow_local_ai INTEGER NOT NULL DEFAULT 1,
        allow_cloud_ai INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS ingestion_jobs (
        id TEXT PRIMARY KEY,
        document_id TEXT NOT NULL,
        job_type TEXT NOT NULL,
        state TEXT NOT NULL,
        progress REAL NOT NULL DEFAULT 0.0,
        attempts INTEGER NOT NULL DEFAULT 0,
        last_error TEXT,
        checkpoint_json TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_ingestion_jobs_state ON ingestion_jobs(state)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS knowledge_relationships (
        id TEXT PRIMARY KEY,
        source_topic_id TEXT NOT NULL,
        target_topic_id TEXT NOT NULL,
        relationship_type TEXT NOT NULL,
        weight REAL NOT NULL DEFAULT 1.0,
        created_at INTEGER NOT NULL,
        UNIQUE(source_topic_id, target_topic_id, relationship_type),
        FOREIGN KEY (source_topic_id) REFERENCES topics (id) ON DELETE CASCADE,
        FOREIGN KEY (target_topic_id) REFERENCES topics (id) ON DELETE CASCADE
      )
    ''');

    // 4. AI Gateway, Model Registry, Automation & Memory
    await db.execute('''
      CREATE TABLE IF NOT EXISTS model_registry (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        provider TEXT NOT NULL,
        task_type TEXT NOT NULL,
        runtime TEXT,
        quantization TEXT,
        file_size_bytes INTEGER NOT NULL DEFAULT 0,
        sha256 TEXT,
        local_path TEXT,
        status TEXT NOT NULL DEFAULT 'available',
        is_active INTEGER NOT NULL DEFAULT 0,
        installed_at INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS ai_usage (
        id TEXT PRIMARY KEY,
        provider TEXT NOT NULL,
        model_id TEXT,
        mode TEXT NOT NULL,
        prompt_tokens INTEGER NOT NULL DEFAULT 0,
        completion_tokens INTEGER NOT NULL DEFAULT 0,
        latency_ms INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS action_logs (
        id TEXT PRIMARY KEY,
        actor TEXT NOT NULL,
        tool_name TEXT NOT NULL,
        args_summary TEXT,
        approval_required INTEGER NOT NULL DEFAULT 0,
        approved INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL,
        result_summary TEXT,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS student_memory (
        id TEXT PRIMARY KEY,
        topic_id TEXT,
        memory_key TEXT NOT NULL,
        memory_value TEXT NOT NULL,
        confidence REAL NOT NULL DEFAULT 0.5,
        updated_at INTEGER NOT NULL
      )
    ''');

    // 5. Learning OS Entities (Tutor, Quizzes, Flashcards, Revision, Mastery)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS conversations (
        id TEXT PRIMARY KEY,
        document_id TEXT,
        topic_id TEXT,
        title TEXT NOT NULL,
        mode TEXT NOT NULL DEFAULT 'my_materials',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS messages (
        id TEXT PRIMARY KEY,
        conversation_id TEXT NOT NULL,
        sender TEXT NOT NULL,
        content TEXT NOT NULL,
        citations_json TEXT,
        provider TEXT,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (conversation_id) REFERENCES conversations (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS quizzes (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        subject_id TEXT,
        topic_id TEXT,
        document_id TEXT,
        difficulty TEXT NOT NULL DEFAULT 'medium',
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS quiz_questions (
        id TEXT PRIMARY KEY,
        quiz_id TEXT NOT NULL,
        question_type TEXT NOT NULL,
        prompt TEXT NOT NULL,
        options_json TEXT,
        correct_answer TEXT NOT NULL,
        explanation TEXT,
        source_ref_json TEXT,
        FOREIGN KEY (quiz_id) REFERENCES quizzes (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS quiz_attempts (
        id TEXT PRIMARY KEY,
        quiz_id TEXT NOT NULL,
        score REAL NOT NULL,
        total_questions INTEGER NOT NULL,
        answers_json TEXT NOT NULL,
        completed_at INTEGER NOT NULL,
        FOREIGN KEY (quiz_id) REFERENCES quizzes (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS flashcards (
        id TEXT PRIMARY KEY,
        topic_id TEXT,
        document_id TEXT,
        front TEXT NOT NULL,
        back TEXT NOT NULL,
        ease_factor REAL NOT NULL DEFAULT 2.5,
        interval_days INTEGER NOT NULL DEFAULT 1,
        repetitions INTEGER NOT NULL DEFAULT 0,
        next_review_at INTEGER NOT NULL,
        lapses INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS revision_plans (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        subject_id TEXT,
        topic_id TEXT,
        exam_date INTEGER,
        scheduled_date INTEGER NOT NULL,
        priority INTEGER NOT NULL DEFAULT 1,
        is_completed INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS topic_mastery (
        id TEXT PRIMARY KEY,
        topic_id TEXT NOT NULL UNIQUE,
        mastery_score REAL NOT NULL DEFAULT 0.0,
        quiz_accuracy REAL NOT NULL DEFAULT 0.0,
        flashcard_retention REAL NOT NULL DEFAULT 0.0,
        mistake_count INTEGER NOT NULL DEFAULT 0,
        last_studied_at INTEGER,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY (topic_id) REFERENCES topics (id) ON DELETE CASCADE
      )
    ''');
  }

  static Future<void> _upgradeSchema(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS folders (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          parent_id TEXT,
          created_at INTEGER NOT NULL
        )
      ''');
      await _addColumnIfMissing(db, 'documents', 'folder_id', 'TEXT');
    }
    if (oldVersion < 3) {
      await _addColumnIfMissing(db, 'tasks', 'category', "TEXT DEFAULT 'General'");
      await _addColumnIfMissing(db, 'tasks', 'priority', "TEXT DEFAULT 'Medium'");

      await db.execute('''
        CREATE TABLE IF NOT EXISTS alarms (
          id TEXT PRIMARY KEY,
          label TEXT NOT NULL,
          time_milliseconds INTEGER NOT NULL,
          is_enabled INTEGER NOT NULL DEFAULT 1,
          created_at INTEGER NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS study_sessions (
          id TEXT PRIMARY KEY,
          start_time INTEGER NOT NULL,
          end_time INTEGER NOT NULL,
          duration_seconds INTEGER NOT NULL,
          created_at INTEGER NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS schedule_items (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          scheduled_time INTEGER NOT NULL,
          is_completed INTEGER NOT NULL DEFAULT 0,
          created_at INTEGER NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS quick_notes (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          content TEXT NOT NULL,
          created_at INTEGER NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS activity_logs (
          id TEXT PRIMARY KEY,
          description TEXT NOT NULL,
          icon_type TEXT NOT NULL,
          created_at INTEGER NOT NULL
        )
      ''');
    }
    if (oldVersion < 4) {
      await _createFamilyInsightsTables(db);
    }
    if (oldVersion < 5) {
      await _applyV5Extensions(db);
    }
  }
}
