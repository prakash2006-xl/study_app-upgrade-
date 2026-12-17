import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:personal_learning_os_client/core/ai/ai_gateway_models.dart';
import 'package:personal_learning_os_client/core/ai/study_ai_gateway.dart';
import 'package:personal_learning_os_client/core/ai/study_ai_provider.dart';
import 'package:personal_learning_os_client/core/ai/usage_manager.dart';
import 'package:personal_learning_os_client/core/database/database_service.dart';
import 'package:personal_learning_os_client/core/database/document_repository.dart';
import 'package:personal_learning_os_client/core/filesystem/filesystem_service.dart';
import 'package:personal_learning_os_client/core/ingestion/document_ingestion_service.dart';
import 'package:personal_learning_os_client/core/metadata/knowledge_manifest_service.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_repository.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_service.dart';
import 'package:personal_learning_os_client/core/rag/local_rag_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeCloudProvider implements StudyAIProvider {
  bool available;
  bool shouldFail;
  final List<StudyRequest> receivedRequests = [];

  _FakeCloudProvider({this.available = true, this.shouldFail = false});

  @override
  String get providerId => 'fake_cloud_provider';

  @override
  Future<ModelCapabilities> capabilities() async => const ModelCapabilities(
        providerId: 'fake_cloud_provider',
        modelId: 'cloud-test-model',
        isLocal: false,
        maxContextTokens: 8192,
      );

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<AIResponse> generate(StudyRequest request) async {
    receivedRequests.add(request);
    if (shouldFail) {
      return AIResponse(
        requestId: request.requestId,
        providerId: providerId,
        modelId: 'cloud-test-model',
        text: '',
        usedCloud: false,
        error: 'Simulated 503 upstream failure',
      );
    }
    return AIResponse(
      requestId: request.requestId,
      providerId: providerId,
      modelId: 'cloud-test-model',
      text: 'Cloud explanation referencing [cloud_doc.md, p.1].',
      usedCloud: true,
      promptTokens: 50,
      completionTokens: 25,
      latencyMs: 42,
    );
  }

  @override
  Future<void> unload() async {}
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  late DocumentRepository docRepo;
  late MetadataRepository metaRepo;
  late DocumentIngestionService ingestionService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('study_mastery_phase5_');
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
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('OfflineFirst never calls cloud, Balanced enforces consent, Advanced routes with minimum context & budget', () async {
    final privateFile = File(p.join(FilesystemService.importedFilesPath!, 'private_doc.md'))
      ..writeAsStringSync('# Confidential Physics\nEntropy increases monotonically in isolated thermodynamics.');
    final cloudFile = File(p.join(FilesystemService.importedFilesPath!, 'cloud_doc.md'))
      ..writeAsStringSync('# Shared Physics\nThermodynamics entropy relates heat transfer and temperature.');

    final privateDoc = Document(id: 'doc-priv', title: 'private_doc.md', filePath: privateFile.path, addedAt: DateTime.now());
    final cloudDoc = Document(id: 'doc-cloud', title: 'cloud_doc.md', filePath: cloudFile.path, addedAt: DateTime.now());
    await docRepo.insertDocument(privateDoc);
    await docRepo.insertDocument(cloudDoc);
    await ingestionService.ingestDocument(privateDoc, syncManifest: false);
    await ingestionService.ingestDocument(cloudDoc, syncManifest: false);

    // Only cloud_doc.md permits Cloud AI
    await metaRepo.setDocumentPermissions(
      documentId: 'doc-cloud',
      allowLocalAi: true,
      allowCloudAi: true,
    );

    final fakeCloud = _FakeCloudProvider(available: true);
    final rag = LocalRagEngine(db: db, metadataRepository: metaRepo);
    final gateway = StudyAiGateway(
      ragEngine: rag,
      localProvider: LocalModelProvider(db: db, ragEngine: rag),
      cloudProvider: fakeCloud,
      usageManager: UsageManager(db),
      resourceProbe: () async => const DeviceResourceSnapshot(availableRamMb: 4096, isOnline: true),
    );

    // 1. Offline First never contacts cloud even on high complexity
    final offlineResp = await gateway.executeStudyRequest(
      query: 'Explain entropy in thermodynamics',
      complexity: TaskComplexity.high,
      config: const AiGatewayConfig(mode: HybridAiMode.offlineFirst, cloudConsentGranted: true),
    );
    expect(offlineResp.usedCloud, isFalse);
    expect(fakeCloud.receivedRequests, isEmpty);
    expect(offlineResp.text, contains('private_doc.md'));

    // 2. Balanced high-complexity without consent stays local and flags requiresCloudConsent
    final unconsented = await gateway.executeStudyRequest(
      query: 'Explain entropy in thermodynamics',
      complexity: TaskComplexity.high,
      config: const AiGatewayConfig(mode: HybridAiMode.balanced, cloudConsentGranted: false),
    );
    expect(unconsented.usedCloud, isFalse);
    expect(unconsented.requiresCloudConsent, isTrue);
    expect(fakeCloud.receivedRequests, isEmpty);

    // 3. Balanced with consent escalates to cloud, omitting private_doc.md from cloud envelope
    final consented = await gateway.executeStudyRequest(
      query: 'Explain entropy in thermodynamics',
      complexity: TaskComplexity.high,
      config: const AiGatewayConfig(
        mode: HybridAiMode.balanced,
        cloudConsentGranted: true,
        dailyCloudRequestBudget: 1,
      ),
    );
    expect(consented.usedCloud, isTrue);
    expect(fakeCloud.receivedRequests.length, 1);
    final sentEnvelope = fakeCloud.receivedRequests.first.promptEnvelope;
    expect(sentEnvelope, contains('cloud_doc.md'));
    expect(sentEnvelope.contains('Confidential Physics'), isFalse);

    // 4. Budget exhausted (dailyCloudRequestBudget == 1 already spent) falls back locally
    final overBudget = await gateway.executeStudyRequest(
      query: 'Explain entropy in thermodynamics',
      complexity: TaskComplexity.high,
      config: const AiGatewayConfig(
        mode: HybridAiMode.advanced,
        cloudConsentGranted: true,
        dailyCloudRequestBudget: 1,
      ),
    );
    expect(overBudget.usedCloud, isFalse);
    expect(fakeCloud.receivedRequests.length, 1);

    final summary = await gateway.usageManager.getUsageSummary();
    expect(summary.todayCloudRequests, 1);
    expect(summary.todayLocalRequests, 3);
  });

  test('Cloud failure falls back to LocalProvider without crash and CloudProvider enforces HTTPS & tokens', () async {
    final docFile = File(p.join(FilesystemService.importedFilesPath!, 'calculus.md'))
      ..writeAsStringSync('# Calculus\nThe derivative measures instantaneous rate of change.');
    final doc = Document(id: 'doc-calc', title: 'calculus.md', filePath: docFile.path, addedAt: DateTime.now());
    await docRepo.insertDocument(doc);
    await ingestionService.ingestDocument(doc, syncManifest: false);

    final failingCloud = _FakeCloudProvider(available: true, shouldFail: true);
    final rag = LocalRagEngine(db: db, metadataRepository: metaRepo);
    final gateway = StudyAiGateway(
      ragEngine: rag,
      localProvider: LocalModelProvider(db: db, ragEngine: rag),
      cloudProvider: failingCloud,
      usageManager: UsageManager(db),
      resourceProbe: () async => const DeviceResourceSnapshot(availableRamMb: 4096, isOnline: true),
    );

    final fallbackResp = await gateway.executeStudyRequest(
      query: 'What does a derivative measure?',
      complexity: TaskComplexity.high,
      config: const AiGatewayConfig(mode: HybridAiMode.advanced, cloudConsentGranted: true),
    );
    expect(fallbackResp.isFallback, isTrue);
    expect(fallbackResp.usedCloud, isFalse);
    expect(fallbackResp.text, contains('calculus.md'));
    expect(fallbackResp.warnings.any((w) => w.contains('fallback')), isTrue);

    // Knowledge library remains intact after provider errors / switches
    expect((await docRepo.getAllDocumentsAcrossFolders()).length, 1);
    expect((await ingestionService.getChunksForDocument('doc-calc')).isNotEmpty, isTrue);

    // Security checks on CloudModelProvider
    expect(CloudModelProvider.isEndpointSecure('http://evil.example.com/ai'), isFalse);
    expect(CloudModelProvider.isEndpointSecure('https://api.studymastery.app/v1'), isTrue);

    final mockHttp = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer ephemeral-test-token');
      return http.Response('{"answer": "HTTPS provider response"}', 200);
    });
    final secureCloud = CloudModelProvider(
      httpClient: mockHttp,
      endpointUrl: 'https://api.studymastery.app/v1',
      credentialReader: () async => 'ephemeral-test-token',
      maxRetries: 0,
    );

    final blocked = await secureCloud.generate(
      const StudyRequest(
        requestId: 'r1',
        query: 'test',
        promptEnvelope: 'test',
        cloudConsentGranted: false,
      ),
    );
    expect(blocked.isSuccess, isFalse);

    final ok = await secureCloud.generate(
      const StudyRequest(
        requestId: 'r2',
        query: 'test',
        promptEnvelope: 'test',
        cloudConsentGranted: true,
      ),
    );
    expect(ok.isSuccess, isTrue);
    expect(ok.text, 'HTTPS provider response');
  });
}
