import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_learning_os_client/core/database/database_service.dart';
import 'package:personal_learning_os_client/core/database/document_repository.dart';
import 'package:personal_learning_os_client/core/filesystem/filesystem_service.dart';
import 'package:personal_learning_os_client/core/metadata/knowledge_manifest_service.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_models.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_repository.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  late DocumentRepository docRepo;
  late MetadataRepository metaRepo;
  late KnowledgeManifestService manifestService;
  late MetadataService metadataService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('study_mastery_phase2_');
    FilesystemService.dataBasePath = tempDir.path;
    FilesystemService.backupsPath = p.join(tempDir.path, 'Backups');
    FilesystemService.manifestPath = p.join(tempDir.path, 'manifest.json');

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
    manifestService = KnowledgeManifestService(metaRepo);
    metadataService = MetadataService(
      repository: metaRepo,
      manifestService: manifestService,
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('Hierarchy, multi-topic linking, user confirmation, duplicates, versions & AI permissions', () async {
    final pdfDir = Directory(p.join(tempDir.path, 'Original_PDFs'))..createSync(recursive: true);
    final fileA = File(p.join(pdfDir.path, 'ml_notes.pdf'))..writeAsStringSync('gradient descent and svm');
    final fileB = File(p.join(pdfDir.path, 'ml_copy.pdf'))..writeAsStringSync('gradient descent and svm');

    final docA = Document(
      id: 'doc-a',
      title: 'ml_notes.pdf',
      filePath: fileA.path,
      addedAt: DateTime.now(),
      fileType: 'pdf',
      relativePath: FilesystemService.toRelativePath(fileA.path, baseDirOverride: tempDir.path),
    );
    final docB = Document(
      id: 'doc-b',
      title: 'ml_copy.pdf',
      filePath: fileB.path,
      addedAt: DateTime.now(),
      fileType: 'pdf',
      relativePath: FilesystemService.toRelativePath(fileB.path, baseDirOverride: tempDir.path),
    );
    await docRepo.insertDocument(docA);
    await docRepo.insertDocument(docB);

    final manifestFile = File(p.join(tempDir.path, 'manifest.json'));
    await metadataService.registerImportedDocument(
      docA,
      folderNameHint: 'Machine Learning',
      manifestFileOverride: manifestFile,
    );
    await metadataService.registerImportedDocument(
      docB,
      folderNameHint: 'Machine Learning',
      manifestFileOverride: manifestFile,
    );

    // Duplicate detection by SHA-256 content hash
    final duplicates = await metadataService.detectDuplicates();
    expect(duplicates.length, 1);
    expect(duplicates.first.documents.map((d) => d.id), containsAll(['doc-a', 'doc-b']));

    // Build Subject -> Unit -> Topic -> Subtopic & M:N association + relationship
    final subject = await metaRepo.findOrCreateSubject(name: 'Machine Learning');
    final unit = await metaRepo.findOrCreateUnit(subjectId: subject.id, name: 'Optimization');
    final topicGrad = await metaRepo.findOrCreateTopic(name: 'Gradient Descent', unitId: unit.id);
    final subtopicSgd = await metaRepo.findOrCreateTopic(
      name: 'Stochastic Gradient Descent',
      unitId: unit.id,
      parentTopicId: topicGrad.id,
    );
    expect(subtopicSgd.isSubtopic, isTrue);

    await metaRepo.upsertKnowledgeRelationship(
      sourceTopicId: topicGrad.id,
      targetTopicId: subtopicSgd.id,
      relationshipType: 'prerequisite',
    );

    // Associate one document with multiple topics, and multiple documents with one topic
    await metaRepo.confirmOrCorrectDocumentTopics(
      documentId: 'doc-a',
      topicIds: [topicGrad.id, subtopicSgd.id],
    );
    await metaRepo.linkDocumentToTopic(
      documentId: 'doc-b',
      topicId: topicGrad.id,
      confidence: 0.9,
      isUserConfirmed: true,
      source: 'user',
    );

    final docsForGrad = await metaRepo.getDocumentsForTopic(topicGrad.id);
    expect(docsForGrad.map((d) => d.id), containsAll(['doc-a', 'doc-b']));

    final bundleA = await metadataService.inspectDocument('doc-a');
    expect(bundleA, isNotNull);
    expect(bundleA!.topics.length, 2);
    expect(bundleA.topics.every((t) => t.link.isUserConfirmed), isTrue);
    expect(bundleA.relatedTopicEdges.length, 1);
    expect(bundleA.versions.length, 1);

    // Cloud AI is blocked by default; local AI allowed by default
    final cloudDefault = await metadataService.getAiAuthorizedMetadata(forCloudAi: true);
    expect(cloudDefault, isEmpty);
    final localDefault = await metadataService.getAiAuthorizedMetadata(forCloudAi: false);
    expect(localDefault.length, 2);

    // Permit Cloud AI for doc-a only
    await metaRepo.setDocumentPermissions(
      documentId: 'doc-a',
      allowLocalAi: true,
      allowCloudAi: true,
    );
    final cloudAfter = await metadataService.getAiAuthorizedMetadata(forCloudAi: true);
    expect(cloudAfter.length, 1);
    expect(cloudAfter.first['document_id'], 'doc-a');
    expect(cloudAfter.first.containsKey('file_path'), isFalse);

    // Stale detection detects modified file content hash
    fileB.writeAsStringSync('modified file contents causing hash mismatch');
    final staleFindings = await metadataService.detectStaleMetadata(baseDirOverride: tempDir.path);
    expect(staleFindings.any((f) => f.documentId == 'doc-b' && f.reason == 'hash_mismatch'), isTrue);
  });

  test('Manifest export, atomic write, corruption recovery, validation, and approval-gated restore', () async {
    final pdfDir = Directory(p.join(tempDir.path, 'Original_PDFs'))..createSync(recursive: true);
    final file1 = File(p.join(pdfDir.path, 'biology.pdf'))..writeAsStringSync('cell biology notes');

    final doc = Document(
      id: 'doc-bio-1',
      title: 'biology.pdf',
      filePath: file1.path,
      addedAt: DateTime.now(),
      fileType: 'pdf',
      relativePath: 'Original_PDFs/biology.pdf',
    );
    await docRepo.insertDocument(doc);
    await metadataService.registerImportedDocument(
      doc,
      folderNameHint: 'Biology',
      syncManifestSnapshot: false,
    );

    final manifestFile = File(p.join(tempDir.path, 'manifest.json'));
    final initialSync = await manifestService.checkSynchronization(manifestFile);
    expect(initialSync.state, ManifestSyncState.manifestMissing);

    // Write twice so `.bak` exists, then corrupt primary and recover
    await manifestService.rebuildManifestFile(manifestFile, baseDirOverride: tempDir.path);
    await manifestService.rebuildManifestFile(manifestFile, baseDirOverride: tempDir.path);

    final inSyncReport = await manifestService.checkSynchronization(manifestFile);
    expect(inSyncReport.state, ManifestSyncState.inSync);
    expect(inSyncReport.databaseDocumentCount, 1);
    expect(inSyncReport.manifestDocumentCount, 1);

    final exportedRaw = await manifestFile.readAsString();
    expect(exportedRaw.contains(tempDir.path), isFalse, reason: 'Manifest must never contain absolute machine paths');

    await manifestFile.writeAsString('{ corrupted json !!!');
    final recovery = await manifestService.readManifestSafely(manifestFile);
    expect(recovery.recovered, isTrue);
    expect(recovery.payload, isNotNull);
    expect(recovery.validation.isValid, isTrue);

    // Validation rejects secrets, absolute paths, traversal, and future schema versions
    final secretManifest = jsonEncode({
      'schema_version': 1,
      'groq_api_key': 'secret-leaked',
      'documents': [],
    });
    expect(manifestService.validateManifestJson(secretManifest).isValid, isFalse);

    final absPathManifest = jsonEncode({
      'schema_version': 1,
      'documents': [
        {
          'id': 'x',
          'title': 'secret.pdf',
          'relative_path': '/home/user/secret.pdf',
        },
      ],
    });
    expect(manifestService.validateManifestJson(absPathManifest).isValid, isFalse);

    final traversalManifest = jsonEncode({
      'schema_version': 1,
      'documents': [
        {
          'id': 'x',
          'title': 'escape.pdf',
          'relative_path': '../../escape.pdf',
        },
      ],
    });
    expect(manifestService.validateManifestJson(traversalManifest).isValid, isFalse);

    final futureSchema = jsonEncode({
      'schema_version': 99,
      'documents': [],
    });
    expect(manifestService.validateManifestJson(futureSchema).isValid, isFalse);

    final v0Schema = jsonEncode({
      'schema_version': 0,
      'documents': [
        {
          'id': 'legacy-1',
          'title': 'legacy.txt',
          'relative_path': 'Imported_Files/legacy.txt',
        },
      ],
    });
    final v0Validation = manifestService.validateManifestJson(v0Schema);
    expect(v0Validation.isValid, isTrue);
    expect(v0Validation.wasMigrated, isTrue);

    // Approval-gated import into a fresh database
    final freshDb = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: DatabaseService.schemaVersion,
        singleInstance: false,
        onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
        onCreate: (d, v) => DatabaseService.createSchemaForTesting(d, v),
      ),
    );
    try {
      final freshMetaRepo = MetadataRepository(freshDb);
      final freshManifestService = KnowledgeManifestService(freshMetaRepo);

      final blocked = await freshManifestService.importManifest(
        exportedRaw,
        userApproved: false,
        baseDirOverride: tempDir.path,
      );
      expect(blocked.applied, isFalse);
      expect(blocked.approvalRequired, isTrue);
      expect((await freshDb.query('documents')).length, 0);

      final preview = await freshManifestService.previewManifestImport(exportedRaw);
      expect(preview.validation.isValid, isTrue);
      expect(preview.incomingDocuments, 1);

      final applied = await freshManifestService.importManifest(
        exportedRaw,
        userApproved: true,
        baseDirOverride: tempDir.path,
      );
      expect(applied.applied, isTrue);
      expect(applied.documentsImported, 1);

      final restoredDocs = await freshDb.query('documents');
      expect(restoredDocs.length, 1);
      expect(restoredDocs.first['id'], 'doc-bio-1');
    } finally {
      await freshDb.close();
    }
  });
}
