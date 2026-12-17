import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_learning_os_client/core/database/database_service.dart';
import 'package:personal_learning_os_client/core/database/document_repository.dart';
import 'package:personal_learning_os_client/core/filesystem/filesystem_service.dart';
import 'package:personal_learning_os_client/core/ingestion/document_ingestion_service.dart';
import 'package:personal_learning_os_client/core/intelligence/knowledge_graph_service.dart';
import 'package:personal_learning_os_client/core/intelligence/student_intelligence_service.dart';
import 'package:personal_learning_os_client/core/intelligence/syllabus_intelligence_service.dart';
import 'package:personal_learning_os_client/core/metadata/knowledge_manifest_service.dart';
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
  late MetadataService metadataService;
  late DocumentIngestionService ingestionService;
  late SyllabusIntelligenceService syllabusService;
  late KnowledgeGraphService graphService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('study_mastery_phase10_');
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
    metadataService = MetadataService(
      repository: metaRepo,
      manifestService: KnowledgeManifestService(metaRepo),
    );
    ingestionService = DocumentIngestionService(
      db: db,
      docRepo: docRepo,
      metaRepo: metaRepo,
      metadataService: metadataService,
    );
    syllabusService = SyllabusIntelligenceService(
      db: db,
      metaRepo: metaRepo,
      docRepo: docRepo,
      metadataService: metadataService,
    );
    graphService = KnowledgeGraphService(
      db: db,
      metaRepo: metaRepo,
      metadataService: metadataService,
      intelligenceService: StudentIntelligenceService(db),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('Syllabus import, editable document coverage mappings & persistent knowledge graph Q&A', () async {
    final svmNotes = File(p.join(FilesystemService.importedFilesPath!, 'ml_lectures.md'))
      ..writeAsStringSync(
        '# Support Vector Machines\n'
        'Support Vector Machines find maximum margin hyperplanes using Gradient Descent optimization.\n',
      );
    final doc = Document(
      id: 'doc-lectures',
      title: 'ml_lectures.md',
      filePath: svmNotes.path,
      addedAt: DateTime.now(),
    );
    await docRepo.insertDocument(doc);
    await ingestionService.ingestDocument(doc, syncManifest: false);

    const syllabusOutline = '''
Unit 1: Mathematical Foundations
1. Linear Algebra
2. Gradient Descent

Unit 2: Supervised Models
1. Support Vector Machines
  - Hyperplane Margin
2. Transformers
''';

    final summary = await syllabusService.importSyllabusText(
      subjectName: 'Machine Learning',
      syllabusText: syllabusOutline,
    );
    expect(summary.unitsCreated, 2);
    expect(summary.topicsCreated, 4);
    expect(summary.subtopicsCreated, 1);

    final reportBefore = await syllabusService.getSyllabusCoverageReport();
    final svmView = reportBefore.firstWhere((v) => v.topic.name == 'Support Vector Machines');
    final transformersView = reportBefore.firstWhere((v) => v.topic.name == 'Transformers');
    expect(svmView.coverage, SyllabusItemCoverage.covered);
    expect(transformersView.coverage, SyllabusItemCoverage.missing);

    // Confirm and edit mappings directly in SQLite
    final linearAlgView = reportBefore.firstWhere((v) => v.topic.name == 'Linear Algebra');
    await syllabusService.confirmMapping(
      documentId: 'doc-lectures',
      topicId: linearAlgView.topic.id,
    );
    final afterConfirm = await syllabusService.getSyllabusCoverageReport();
    final confirmedLa = afterConfirm.firstWhere((v) => v.topic.id == linearAlgView.topic.id);
    expect(confirmedLa.coverage, SyllabusItemCoverage.covered);
    expect(confirmedLa.mappedDocuments.first.link.isUserConfirmed, isTrue);

    await syllabusService.removeMapping(
      documentId: 'doc-lectures',
      topicId: linearAlgView.topic.id,
    );

    // Build prerequisite graph: Linear Algebra -> Gradient Descent -> Support Vector Machines
    final gdView = afterConfirm.firstWhere((v) => v.topic.name == 'Gradient Descent');
    await graphService.addRelationship(
      sourceTopicId: linearAlgView.topic.id,
      targetTopicId: gdView.topic.id,
      relationshipType: 'prerequisite',
    );
    await graphService.addRelationship(
      sourceTopicId: gdView.topic.id,
      targetTopicId: svmView.topic.id,
      relationshipType: 'prerequisite',
    );

    // Re-instantiate fresh graph service to prove persistence in SQLite
    final freshGraph = KnowledgeGraphService(
      db: db,
      metaRepo: metaRepo,
      metadataService: metadataService,
      intelligenceService: StudentIntelligenceService(db),
    );

    final beforeSvm = await freshGraph.answerGraphQuestion('What should I study before Support Vector Machines?');
    expect(beforeSvm.matchedTopics.map((t) => t.name).toList(), ['Linear Algebra', 'Gradient Descent']);

    final dependsOnGd = await freshGraph.answerGraphQuestion('Which topics depend on Gradient Descent?');
    expect(dependsOnGd.matchedTopics.map((t) => t.name), contains('Support Vector Machines'));

    final missingQ = await freshGraph.answerGraphQuestion('Which syllabus topics have no uploaded material?');
    expect(missingQ.matchedTopics.map((t) => t.name), contains('Transformers'));

    final practiceQ = await freshGraph.answerGraphQuestion('Which topics need more practice?');
    expect(practiceQ.matchedTopics, isNotEmpty);

    // Manifest updated with relationships
    final manifestJson = File(FilesystemService.manifestPath!).readAsStringSync();
    expect(manifestJson, contains('"prerequisite"'));
  });
}
