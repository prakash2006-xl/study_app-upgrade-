import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../database/database_service.dart';
import '../database/document_repository.dart';
import '../filesystem/filesystem_service.dart';
import 'metadata_models.dart';
import 'metadata_repository.dart';

class KnowledgeManifestService {
  final MetadataRepository _repo;

  KnowledgeManifestService(this._repo);

  static const Set<String> _forbiddenCredentialKeys = {
    'api_key',
    'apikey',
    'secret',
    'client_secret',
    'access_token',
    'refresh_token',
    'token',
    'password',
    'authorization',
    'private_key',
    'groq_api_key',
  };

  /// Builds a normalized, secret-free, relative-path Knowledge Manifest directly from SQLite.
  Future<KnowledgeManifest> buildManifestFromDatabase({
    String libraryId = kDefaultManifestLibraryId,
    String? baseDirOverride,
  }) async {
    final db = _repo.database;
    final subjects = await _repo.getSubjects();
    final units = await _repo.getUnits();
    final topics = await _repo.getTopics();
    final relationships = await _repo.getAllRelationships();

    final docRows = await db.query('documents', orderBy: 'added_at ASC');
    final allLinks = await _repo.getAllDocumentTopicLinks();
    final allClassifications = await _repo.getAllLatestClassifications();
    final allPermissions = await _repo.getAllPermissions();

    final linksByDoc = <String, List<DocumentTopicLink>>{};
    for (final link in allLinks) {
      linksByDoc.putIfAbsent(link.documentId, () => []).add(link);
    }

    final classificationByDoc = {for (final c in allClassifications) c.documentId: c};
    final permissionByDoc = {for (final perm in allPermissions) perm.documentId: perm};

    final manifestDocs = <ManifestDocumentEntry>[];
    for (final row in docRows) {
      final doc = Document.fromMap(row);
      final rawRef = (doc.relativePath != null && doc.relativePath!.isNotEmpty)
          ? doc.relativePath!
          : doc.filePath;
      final safeRelPath = FilesystemService.toRelativePath(
        rawRef,
        baseDirOverride: baseDirOverride,
      );

      final links = linksByDoc[doc.id] ?? const [];
      final latestClass = classificationByDoc[doc.id];
      final perm = permissionByDoc[doc.id];

      final confidence = latestClass?.confidence ??
          (links.isNotEmpty
              ? links.map((l) => l.confidence).reduce((a, b) => a > b ? a : b)
              : 0.0);

      manifestDocs.add(
        ManifestDocumentEntry(
          id: doc.id,
          title: doc.title,
          fileType: doc.fileType ??
              p.extension(doc.title).replaceFirst('.', '').toLowerCase(),
          contentHash: doc.contentHash,
          relativePath: safeRelPath,
          folderId: doc.folderId,
          pageCount: doc.pageCount,
          topicAssociations: links,
          classificationConfidence: confidence,
          extractionStatus: doc.extractionStatus,
          indexingStatus: doc.indexingStatus,
          allowLocalAi: perm?.allowLocalAi ?? true,
          allowCloudAi: perm?.allowCloudAi ?? false,
          createdAt: doc.addedAt,
          updatedAt: doc.updatedAt ?? doc.addedAt,
        ),
      );
    }

    return KnowledgeManifest(
      schemaVersion: kManifestSchemaVersion,
      libraryId: libraryId,
      lastUpdated: DateTime.now().toUtc(),
      subjects: subjects,
      units: units,
      topics: topics,
      documents: manifestDocs,
      relationships: relationships,
    );
  }

  /// Atomically writes [manifest] to [targetFile] using a temp file and `.bak` backup
  /// so an interrupted write never corrupts the saved manifest snapshot.
  Future<File> writeManifestAtomically(
    KnowledgeManifest manifest,
    File targetFile,
  ) async {
    final encoded = manifest.toPrettyJson();
    final validation = validateManifestJson(encoded);
    if (!validation.isValid) {
      throw StateError('Refusing to write invalid manifest: ${validation.errors.join('; ')}');
    }

    await targetFile.parent.create(recursive: true);
    final tempFile = File('${targetFile.path}.tmp');
    final backupFile = File('${targetFile.path}.bak');

    final raf = await tempFile.open(mode: FileMode.write);
    try {
      await raf.writeString(encoded);
      await raf.flush();
    } finally {
      await raf.close();
    }

    if (await targetFile.exists()) {
      await targetFile.copy(backupFile.path);
    }

    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    return tempFile.rename(targetFile.path);
  }

  Future<File> rebuildManifestFile(
    File targetFile, {
    String libraryId = kDefaultManifestLibraryId,
    String? baseDirOverride,
  }) async {
    final manifest = await buildManifestFromDatabase(
      libraryId: libraryId,
      baseDirOverride: baseDirOverride,
    );
    return writeManifestAtomically(manifest, targetFile);
  }

  /// Reads [targetFile] safely and attempts recovery from `.bak` or `.tmp` if primary JSON
  /// was interrupted or corrupted.
  Future<({Map<String, dynamic>? payload, bool recovered, ManifestValidationResult validation})>
      readManifestSafely(File targetFile) async {
    Future<({Map<String, dynamic>? payload, ManifestValidationResult validation})> tryFile(
      File file,
    ) async {
      if (!await file.exists()) {
        return (
          payload: null,
          validation: const ManifestValidationResult(
            isValid: false,
            errors: ['Manifest file does not exist.'],
          ),
        );
      }
      try {
        final raw = await file.readAsString();
        final validation = validateManifestJson(raw);
        if (!validation.isValid) {
          return (payload: null, validation: validation);
        }
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final migrated = migrateManifestPayload(decoded);
        return (payload: migrated, validation: validation);
      } catch (e) {
        return (
          payload: null,
          validation: ManifestValidationResult(
            isValid: false,
            errors: ['Failed to parse ${p.basename(file.path)}: $e'],
          ),
        );
      }
    }

    final primary = await tryFile(targetFile);
    if (primary.payload != null) {
      return (payload: primary.payload, recovered: false, validation: primary.validation);
    }

    final backupFile = File('${targetFile.path}.bak');
    final backupResult = await tryFile(backupFile);
    if (backupResult.payload != null) {
      await backupFile.copy(targetFile.path);
      return (
        payload: backupResult.payload,
        recovered: true,
        validation: backupResult.validation,
      );
    }

    final tempFile = File('${targetFile.path}.tmp');
    final tempResult = await tryFile(tempFile);
    if (tempResult.payload != null) {
      await tempFile.copy(targetFile.path);
      return (
        payload: tempResult.payload,
        recovered: true,
        validation: tempResult.validation,
      );
    }

    return (payload: null, recovered: false, validation: primary.validation);
  }

  /// Validates structure, schema version, credential absence, and relative paths.
  ManifestValidationResult validateManifestJson(String rawJson) {
    final errors = <String>[];
    final warnings = <String>[];

    dynamic decoded;
    try {
      decoded = jsonDecode(rawJson);
    } catch (e) {
      return ManifestValidationResult(
        isValid: false,
        errors: ['Invalid JSON syntax: $e'],
      );
    }

    if (decoded is! Map<String, dynamic>) {
      return const ManifestValidationResult(
        isValid: false,
        errors: ['Manifest root must be a JSON object.'],
      );
    }

    final dynamic rawSchemaVersion = decoded['schema_version'];
    if (rawSchemaVersion is! int) {
      errors.add('Missing or non-integer schema_version.');
    } else if (rawSchemaVersion < 0) {
      errors.add('Invalid negative schema_version: $rawSchemaVersion.');
    } else if (rawSchemaVersion > kManifestSchemaVersion) {
      errors.add(
        'Unsupported future manifest schema_version $rawSchemaVersion (supported <= $kManifestSchemaVersion).',
      );
    }

    final bool wasMigrated = rawSchemaVersion is int && rawSchemaVersion < kManifestSchemaVersion;

    _scanForForbiddenContent(decoded, pathPrefix: r'$', errors: errors);

    for (final section in const ['subjects', 'units', 'topics', 'documents', 'relationships']) {
      final value = decoded[section];
      if (value != null && value is! List) {
        errors.add('Section "$section" must be a JSON array.');
      }
    }

    final documents = decoded['documents'];
    if (documents is List) {
      final seenDocIds = <String>{};
      for (int i = 0; i < documents.length; i++) {
        final item = documents[i];
        if (item is! Map) {
          errors.add('documents[$i] must be an object.');
          continue;
        }
        final id = item['id']?.toString() ?? '';
        final title = item['title']?.toString() ?? '';
        final relPath = item['relative_path']?.toString() ?? '';

        if (id.isEmpty) errors.add('documents[$i] is missing id.');
        if (title.isEmpty) errors.add('documents[$i] is missing title.');
        if (!seenDocIds.add(id)) errors.add('Duplicate document id "$id" in manifest.');

        if (relPath.isEmpty || !FilesystemService.isSafeRelativePath(relPath)) {
          errors.add(
            'documents[$i] has unsafe or absolute relative_path "$relPath". Only relative library paths are allowed.',
          );
        }

        if (item.containsKey('full_text') || item.containsKey('raw_content')) {
          errors.add(
            'documents[$i] embeds raw document content; manifests must store metadata only.',
          );
        }
      }
    } else if (!wasMigrated) {
      warnings.add('Manifest contains no documents array.');
    }

    return ManifestValidationResult(
      isValid: errors.isEmpty,
      schemaVersion: rawSchemaVersion is int ? rawSchemaVersion : null,
      wasMigrated: wasMigrated,
      errors: errors,
      warnings: warnings,
    );
  }

  /// Migrates older manifest schema versions (e.g., v0) to [kManifestSchemaVersion].
  Map<String, dynamic> migrateManifestPayload(Map<String, dynamic> raw) {
    final copy = Map<String, dynamic>.from(raw);
    final version = (copy['schema_version'] as int?) ?? 0;

    if (version == 0) {
      copy['schema_version'] = kManifestSchemaVersion;
      copy.putIfAbsent('library_id', () => kDefaultManifestLibraryId);
      copy.putIfAbsent('last_updated', () => DateTime.now().toUtc().toIso8601String());
      copy.putIfAbsent('subjects', () => const []);
      copy.putIfAbsent('units', () => const []);
      copy.putIfAbsent('topics', () => const []);
      copy.putIfAbsent('documents', () => const []);
      copy.putIfAbsent('relationships', () => const []);
    }

    return copy;
  }

  Future<ManifestSyncReport> checkSynchronization(File targetFile) async {
    final dbDocs = await _repo.database.query('documents', columns: ['id']);
    final dbTopics = await _repo.database.query('topics', columns: ['id']);

    if (!await targetFile.exists() &&
        !await File('${targetFile.path}.bak').exists() &&
        !await File('${targetFile.path}.tmp').exists()) {
      return ManifestSyncReport(
        state: ManifestSyncState.manifestMissing,
        summary: 'Manifest snapshot has not been generated yet.',
        databaseDocumentCount: dbDocs.length,
        manifestDocumentCount: 0,
        databaseTopicCount: dbTopics.length,
        manifestTopicCount: 0,
      );
    }

    final readResult = await readManifestSafely(targetFile);
    if (readResult.payload == null) {
      return ManifestSyncReport(
        state: ManifestSyncState.manifestCorrupt,
        summary: 'Manifest snapshot is corrupt: ${readResult.validation.errors.join('; ')}',
        databaseDocumentCount: dbDocs.length,
        manifestDocumentCount: 0,
        databaseTopicCount: dbTopics.length,
        manifestTopicCount: 0,
      );
    }

    final payload = readResult.payload!;
    final manifestDocs = (payload['documents'] as List?) ?? const [];
    final manifestTopics = (payload['topics'] as List?) ?? const [];

    if (dbDocs.length > manifestDocs.length || dbTopics.length > manifestTopics.length) {
      return ManifestSyncReport(
        state: ManifestSyncState.databaseAhead,
        summary:
            'SQLite has newer records (${dbDocs.length} docs, ${dbTopics.length} topics vs manifest ${manifestDocs.length} docs, ${manifestTopics.length} topics). Rebuild manifest recommended.',
        databaseDocumentCount: dbDocs.length,
        manifestDocumentCount: manifestDocs.length,
        databaseTopicCount: dbTopics.length,
        manifestTopicCount: manifestTopics.length,
        recoveredFromBackupOrTemp: readResult.recovered,
      );
    }

    if (dbDocs.length != manifestDocs.length || dbTopics.length != manifestTopics.length) {
      return ManifestSyncReport(
        state: ManifestSyncState.manifestDifferent,
        summary:
            'Manifest counts differ from SQLite (${manifestDocs.length} vs ${dbDocs.length} docs).',
        databaseDocumentCount: dbDocs.length,
        manifestDocumentCount: manifestDocs.length,
        databaseTopicCount: dbTopics.length,
        manifestTopicCount: manifestTopics.length,
        recoveredFromBackupOrTemp: readResult.recovered,
      );
    }

    return ManifestSyncReport(
      state: ManifestSyncState.inSync,
      summary: 'SQLite and Knowledge Manifest are synchronized (${dbDocs.length} documents).',
      databaseDocumentCount: dbDocs.length,
      manifestDocumentCount: manifestDocs.length,
      databaseTopicCount: dbTopics.length,
      manifestTopicCount: manifestTopics.length,
      recoveredFromBackupOrTemp: readResult.recovered,
    );
  }

  /// Validates and previews a manifest import without modifying SQLite.
  Future<ManifestImportPreview> previewManifestImport(String rawJson) async {
    final validation = validateManifestJson(rawJson);
    if (!validation.isValid) {
      return ManifestImportPreview(validation: validation);
    }

    final payload = migrateManifestPayload(jsonDecode(rawJson) as Map<String, dynamic>);
    final subjects = (payload['subjects'] as List?) ?? const [];
    final units = (payload['units'] as List?) ?? const [];
    final topics = (payload['topics'] as List?) ?? const [];
    final documents = (payload['documents'] as List?) ?? const [];
    final relationships = (payload['relationships'] as List?) ?? const [];

    final existingRows = await _repo.database.query('documents', columns: ['id']);
    final existingIds = existingRows.map((r) => r['id'] as String).toSet();
    int conflicts = 0;
    for (final d in documents) {
      if (d is Map && existingIds.contains(d['id']?.toString())) {
        conflicts++;
      }
    }

    return ManifestImportPreview(
      validation: validation,
      incomingSubjects: subjects.length,
      incomingUnits: units.length,
      incomingTopics: topics.length,
      incomingDocuments: documents.length,
      incomingRelationships: relationships.length,
      conflictingDocuments: conflicts,
      requiresExplicitApproval: true,
    );
  }

  /// Imports a validated manifest into SQLite ONLY when [userApproved] is explicitly true.
  /// Never overwrites user data silently.
  Future<ManifestImportResult> importManifest(
    String rawJson, {
    required bool userApproved,
    ManifestConflictStrategy strategy = ManifestConflictStrategy.mergeNonDestructive,
    File? sqliteDbFileForBackup,
    String? baseDirOverride,
  }) async {
    if (!userApproved) {
      return const ManifestImportResult(
        applied: false,
        approvalRequired: true,
        message: 'Manifest import requires explicit user validation and approval.',
      );
    }

    final validation = validateManifestJson(rawJson);
    if (!validation.isValid) {
      return ManifestImportResult(
        applied: false,
        approvalRequired: false,
        message: 'Manifest validation failed: ${validation.errors.join('; ')}',
      );
    }

    if (sqliteDbFileForBackup != null && await sqliteDbFileForBackup.exists()) {
      await DatabaseService.backupDatabaseFile(
        sqliteDbFileForBackup.path,
        versionTag: 'pre_manifest_import',
      );
    }

    final payload = migrateManifestPayload(jsonDecode(rawJson) as Map<String, dynamic>);
    final subjects = (payload['subjects'] as List?) ?? const [];
    final units = (payload['units'] as List?) ?? const [];
    final topics = (payload['topics'] as List?) ?? const [];
    final documents = (payload['documents'] as List?) ?? const [];
    final relationships = (payload['relationships'] as List?) ?? const [];

    int subjectsCount = 0;
    int unitsCount = 0;
    int topicsCount = 0;
    int docsCount = 0;
    int relsCount = 0;

    final db = _repo.database;
    await db.transaction((txn) async {
      final conflictAlg = strategy == ManifestConflictStrategy.replaceExistingWithApproval
          ? ConflictAlgorithm.replace
          : ConflictAlgorithm.ignore;

      for (final rawSubj in subjects) {
        if (rawSubj is! Map) continue;
        final id = rawSubj['id']?.toString() ?? '';
        final name = rawSubj['name']?.toString() ?? '';
        if (id.isEmpty || name.isEmpty) continue;
        await txn.insert(
          'subjects',
          {
            'id': id,
            'name': name,
            'description': rawSubj['description']?.toString(),
            'color_hex': rawSubj['color_hex']?.toString(),
            'created_at': _parseTimestamp(rawSubj['created_at']),
            'updated_at': _parseTimestamp(rawSubj['updated_at']),
          },
          conflictAlgorithm: conflictAlg,
        );
        subjectsCount++;
      }

      for (final rawUnit in units) {
        if (rawUnit is! Map) continue;
        final id = rawUnit['id']?.toString() ?? '';
        final subjectId = rawUnit['subject_id']?.toString() ?? '';
        final name = rawUnit['name']?.toString() ?? '';
        if (id.isEmpty || subjectId.isEmpty || name.isEmpty) continue;
        await txn.insert(
          'units',
          {
            'id': id,
            'subject_id': subjectId,
            'name': name,
            'order_index': (rawUnit['order_index'] as int?) ?? 0,
            'created_at': _parseTimestamp(rawUnit['created_at']),
          },
          conflictAlgorithm: conflictAlg,
        );
        unitsCount++;
      }

      for (final rawTopic in topics) {
        if (rawTopic is! Map) continue;
        final id = rawTopic['id']?.toString() ?? '';
        final name = rawTopic['name']?.toString() ?? '';
        if (id.isEmpty || name.isEmpty) continue;
        await txn.insert(
          'topics',
          {
            'id': id,
            'unit_id': rawTopic['unit_id']?.toString(),
            'parent_topic_id': rawTopic['parent_topic_id']?.toString(),
            'name': name,
            'summary': rawTopic['summary']?.toString(),
            'created_at': _parseTimestamp(rawTopic['created_at']),
          },
          conflictAlgorithm: conflictAlg,
        );
        topicsCount++;
      }

      for (final rawDoc in documents) {
        if (rawDoc is! Map) continue;
        final id = rawDoc['id']?.toString() ?? '';
        final title = rawDoc['title']?.toString() ?? '';
        final relPath = rawDoc['relative_path']?.toString() ?? '';
        if (id.isEmpty || title.isEmpty || relPath.isEmpty) continue;

        final existing = await txn.query(
          'documents',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );

        final resolvedPath = FilesystemService.resolveRelativePath(
              relPath,
              baseDirOverride: baseDirOverride,
            ) ??
            relPath;

        if (existing.isEmpty) {
          await txn.insert(
            'documents',
            {
              'id': id,
              'title': title,
              'file_path': resolvedPath,
              'folder_id': rawDoc['folder_id']?.toString(),
              'added_at': _parseTimestamp(rawDoc['created_at']),
              'file_type': rawDoc['file_type']?.toString(),
              'content_hash': rawDoc['content_hash']?.toString(),
              'relative_path': relPath,
              'page_count': (rawDoc['page_count'] as int?) ?? 0,
              'extraction_status': rawDoc['extraction_status']?.toString() ?? 'pending',
              'indexing_status': rawDoc['indexing_status']?.toString() ?? 'pending',
              'updated_at': _parseTimestamp(rawDoc['updated_at']),
            },
          );
          docsCount++;
        } else if (strategy == ManifestConflictStrategy.replaceExistingWithApproval) {
          final existingFilePath = existing.first['file_path'] as String? ?? '';
          await txn.update(
            'documents',
            {
              'title': title,
              'file_path': existingFilePath.isNotEmpty ? existingFilePath : resolvedPath,
              'file_type': rawDoc['file_type']?.toString(),
              'content_hash': rawDoc['content_hash']?.toString(),
              'relative_path': relPath,
              'page_count': (rawDoc['page_count'] as int?) ?? 0,
              'extraction_status': rawDoc['extraction_status']?.toString() ?? 'pending',
              'indexing_status': rawDoc['indexing_status']?.toString() ?? 'pending',
              'updated_at': _parseTimestamp(rawDoc['updated_at']),
            },
            where: 'id = ?',
            whereArgs: [id],
          );
          docsCount++;
        }

        // Permissions
        final permExisting = await txn.query(
          'document_permissions',
          where: 'document_id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (permExisting.isEmpty ||
            strategy == ManifestConflictStrategy.replaceExistingWithApproval) {
          await txn.insert(
            'document_permissions',
            {
              'id': permExisting.isNotEmpty
                  ? permExisting.first['id'] as String
                  : 'perm-$id',
              'document_id': id,
              'allow_local_ai': (rawDoc['allow_local_ai'] as bool? ?? true) ? 1 : 0,
              'allow_cloud_ai': (rawDoc['allow_cloud_ai'] as bool? ?? false) ? 1 : 0,
              'updated_at': DateTime.now().millisecondsSinceEpoch,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }

        // Topic associations
        final assocs = (rawDoc['topic_associations'] as List?) ?? const [];
        for (final assoc in assocs) {
          if (assoc is! Map) continue;
          final assocId = assoc['id']?.toString() ?? 'dt-$id-${assoc['topic_id']}';
          final topicId = assoc['topic_id']?.toString() ?? '';
          if (topicId.isEmpty) continue;
          await txn.insert(
            'document_topics',
            {
              'id': assocId,
              'document_id': id,
              'topic_id': topicId,
              'confidence': (assoc['confidence'] as num?)?.toDouble() ?? 1.0,
              'is_user_confirmed': (assoc['is_user_confirmed'] as bool? ?? false) ? 1 : 0,
              'source': assoc['source']?.toString() ?? 'manifest',
              'created_at': _parseTimestamp(assoc['created_at']),
            },
            conflictAlgorithm: conflictAlg,
          );
        }
      }

      for (final rawRel in relationships) {
        if (rawRel is! Map) continue;
        final id = rawRel['id']?.toString() ?? '';
        final src = rawRel['source_topic_id']?.toString() ?? '';
        final dst = rawRel['target_topic_id']?.toString() ?? '';
        final relType = rawRel['relationship_type']?.toString() ?? '';
        if (id.isEmpty ||
            src.isEmpty ||
            dst.isEmpty ||
            !kKnowledgeRelationshipTypes.contains(relType)) {
          continue;
        }
        await txn.insert(
          'knowledge_relationships',
          {
            'id': id,
            'source_topic_id': src,
            'target_topic_id': dst,
            'relationship_type': relType,
            'weight': (rawRel['weight'] as num?)?.toDouble() ?? 1.0,
            'created_at': _parseTimestamp(rawRel['created_at']),
          },
          conflictAlgorithm: conflictAlg,
        );
        relsCount++;
      }
    });

    return ManifestImportResult(
      applied: true,
      approvalRequired: false,
      message: 'Imported manifest snapshot cleanly ($docsCount documents processed).',
      subjectsImported: subjectsCount,
      unitsImported: unitsCount,
      topicsImported: topicsCount,
      documentsImported: docsCount,
      relationshipsImported: relsCount,
    );
  }

  void _scanForForbiddenContent(
    dynamic node, {
    required String pathPrefix,
    required List<String> errors,
  }) {
    if (node is Map) {
      for (final entry in node.entries) {
        final keyLower = entry.key.toString().toLowerCase();
        if (_forbiddenCredentialKeys.contains(keyLower)) {
          errors.add('Forbidden credential key "$keyLower" detected at $pathPrefix.');
        }
        _scanForForbiddenContent(
          entry.value,
          pathPrefix: '$pathPrefix.$keyLower',
          errors: errors,
        );
      }
    } else if (node is List) {
      for (int i = 0; i < node.length; i++) {
        _scanForForbiddenContent(
          node[i],
          pathPrefix: '$pathPrefix[$i]',
          errors: errors,
        );
      }
    }
  }

  int _parseTimestamp(dynamic value) {
    if (value is int) return value;
    if (value is String) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) return parsed.millisecondsSinceEpoch;
    }
    return DateTime.now().millisecondsSinceEpoch;
  }
}

final knowledgeManifestServiceProvider = FutureProvider<KnowledgeManifestService>((ref) async {
  final repo = await ref.watch(metadataRepositoryProvider.future);
  return KnowledgeManifestService(repo);
});
