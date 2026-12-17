import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:personal_learning_os_client/core/database/database_service.dart';
import 'package:personal_learning_os_client/core/database/document_repository.dart';
import 'package:personal_learning_os_client/core/filesystem/filesystem_service.dart';
import 'package:personal_learning_os_client/core/models/local_runtime_manager.dart';
import 'package:personal_learning_os_client/core/models/model_catalog.dart';
import 'package:personal_learning_os_client/core/models/model_download_manager.dart';
import 'package:personal_learning_os_client/core/models/model_marketplace_models.dart';
import 'package:personal_learning_os_client/core/models/model_marketplace_service.dart';
import 'package:personal_learning_os_client/features/models/presentation/model_manager_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Model Marketplace Runtime & Download Tests', () {
    late Directory tempDir;
    late Directory modelsDir;
    late Database db;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('study_mastery_phase6_');
      modelsDir = Directory(p.join(tempDir.path, 'LearningOS_Data', 'Models'))
        ..createSync(recursive: true);
      FilesystemService.dataBasePath = p.join(tempDir.path, 'LearningOS_Data');
      FilesystemService.modelsPath = modelsDir.path;
      FilesystemService.modelsTempPath = p.join(modelsDir.path, '.tmp');

      db = await databaseFactory.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: DatabaseService.schemaVersion,
          singleInstance: false,
          onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
          onCreate: (d, v) => DatabaseService.createSchemaForTesting(d, v),
        ),
      );
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('2-4 GB RAM compatibility rules, single-model memory manager & pressure unload', () async {
      final qwen = ModelCatalog.defaultEntries.firstWhere((e) => e.id == 'qwen2.5-0.5b-instruct-q4');
      final gemma = ModelCatalog.defaultEntries.firstWhere((e) => e.id == 'gemma-3-1b-it-q4');
      final embed = ModelCatalog.defaultEntries.firstWhere((e) => e.id == 'bge-micro-v2-embed-q8');

      expect(ModelCatalog.evaluateCompatibility(qwen, totalDeviceRamMb: 2048).isCompatible, isFalse);
      expect(ModelCatalog.evaluateCompatibility(gemma, totalDeviceRamMb: 2048).isCompatible, isFalse);
      expect(ModelCatalog.evaluateCompatibility(embed, totalDeviceRamMb: 2048).isCompatible, isTrue);

      final qwen3Gb = ModelCatalog.evaluateCompatibility(qwen, totalDeviceRamMb: 3072);
      expect(qwen3Gb.isCompatible, isTrue);
      expect(qwen3Gb.recommendedContextTokens, 768);
      expect(ModelCatalog.evaluateCompatibility(gemma, totalDeviceRamMb: 3072).isCompatible, isFalse);

      expect(ModelCatalog.evaluateCompatibility(gemma, totalDeviceRamMb: 4096).isCompatible, isTrue);

      final f1 = File(p.join(modelsDir.path, 'm1.bin'))..writeAsStringSync('model-1-weights');
      final f2 = File(p.join(modelsDir.path, 'm2.bin'))..writeAsStringSync('model-2-weights');

      final memMgr = LocalRuntimeMemoryManager();
      expect(await memMgr.loadLargeModel(modelId: 'm1', localPath: f1.path, contextLimit: 512), isTrue);
      expect(memMgr.activeLargeModelId, 'm1');
      expect(await memMgr.loadLargeModel(modelId: 'm2', localPath: f2.path, contextLimit: 768), isTrue);
      expect(memMgr.activeLargeModelId, 'm2');

      memMgr.didHaveMemoryPressure();
      expect(memMgr.activeLargeModelId, isNull);
      expect(memMgr.memoryPressureUnloadCount, 1);
    });

    test('Corrupt downloads rejected, resumable Range installs verified, and uninstall preserves study docs', () async {
      final fullPayload = utf8.encode('GGUF_QUANTIZED_WEIGHTS_VERIFIED_STUDY_MASTERY_v1');
      final expectedSha = sha256.convert(fullPayload).toString();

      final testEntry = CatalogModelEntry(
        id: 'qwen2.5-0.5b-instruct-q4',
        name: 'Qwen 2.5 0.5B Test',
        publisher: 'Qwen',
        license: 'Apache-2.0',
        description: 'Test entry',
        componentType: ModelComponentType.localLlm,
        runtime: ModelRuntimeBackend.llamaCpp,
        quantization: 'Q4_K_M',
        version: '1.0.0',
        fileSizeBytes: fullPayload.length,
        estimatedPeakRamMb: 900,
        minimumDeviceRamMb: 3072,
        sha256: expectedSha,
        downloadUrl: 'https://huggingface.co/Qwen/test.gguf',
        publisherSignatureKey: 'qwen-official-release',
      );

      final corruptClient = MockClient(
        (req) async => http.Response('corrupted-bytes', 200),
      );
      final corruptDm = ModelDownloadManager(httpClient: corruptClient);
      final corruptRes = await corruptDm.downloadVerifyAndInstall(
        entry: testEntry,
        deviceRamMb: 4096,
        modelsDirOverride: modelsDir.path,
      );
      expect(corruptRes.success, isFalse);
      expect(corruptRes.error, contains('SHA-256 mismatch'));
      expect(corruptDm.tempPartFileFor(testEntry.id, modelsDirOverride: modelsDir.path).existsSync(), isFalse);
      expect(corruptDm.installedFileFor(testEntry.id, modelsDirOverride: modelsDir.path).existsSync(), isFalse);

      final splitIdx = fullPayload.length ~/ 2;
      final partialFile = corruptDm.tempPartFileFor(testEntry.id, modelsDirOverride: modelsDir.path)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(fullPayload.sublist(0, splitIdx));

      final resumeClient = MockClient((req) async {
        expect(req.headers['Range'], 'bytes=$splitIdx-');
        return http.Response.bytes(fullPayload.sublist(splitIdx), 206);
      });
      final resumeDm = ModelDownloadManager(httpClient: resumeClient);
      final marketplace = ModelMarketplaceService(
        db: db,
        downloadManager: resumeDm,
        catalogEntries: [testEntry],
      );

      final installRes = await resumeDm.downloadVerifyAndInstall(
        entry: testEntry,
        deviceRamMb: 4096,
        modelsDirOverride: modelsDir.path,
      );
      expect(installRes.success, isTrue);
      expect(installRes.sha256, expectedSha);
      expect(partialFile.existsSync(), isFalse);

      final verifyStageFile = File(p.join(modelsDir.path, '.tmp', 'restage.part'))
        ..writeAsBytesSync(fullPayload);
      await marketplace.installFromVerifiedTempFile(
        entry: testEntry,
        tempFile: verifyStageFile,
        deviceRamMb: 4096,
        modelsDirOverride: modelsDir.path,
      );

      final blockedAct = await marketplace.activateModel(
        modelId: testEntry.id,
        deviceRamMb: 2048,
      );
      expect(blockedAct.activated, isFalse);

      final okAct = await marketplace.activateModel(
        modelId: testEntry.id,
        deviceRamMb: 4096,
      );
      expect(okAct.activated, isTrue);
      expect((await marketplace.getActiveModel())?.id, testEntry.id);

      final docRepo = DocumentRepository(db);
      await docRepo.insertDocument(
        Document(
          id: 'study-doc-keep',
          title: 'organic_chemistry.pdf',
          filePath: 'Original_PDFs/organic_chemistry.pdf',
          addedAt: DateTime.now(),
        ),
      );

      await marketplace.uninstallModel(testEntry.id, modelsDirOverride: modelsDir.path);
      expect(resumeDm.installedFileFor(testEntry.id, modelsDirOverride: modelsDir.path).existsSync(), isFalse);
      expect(await marketplace.getActiveModel(), isNull);

      final docsRemaining = await docRepo.getAllDocumentsAcrossFolders();
      expect(docsRemaining.length, 1);
      expect(docsRemaining.first.id, 'study-doc-keep');
    });
  });

  testWidgets('ModelManagerScreen renders catalog & memory panel cleanly', (tester) async {
    final seededRecords = ModelCatalog.defaultEntries
        .map(
          (entry) => InstalledModelRecord(
            id: entry.id,
            name: entry.name,
            provider: entry.publisher,
            taskType: entry.taskTypeKey,
            runtime: entry.runtimeKey,
            quantization: entry.quantization,
            fileSizeBytes: entry.fileSizeBytes,
            sha256: entry.sha256,
            status: 'available',
            isActive: false,
          ),
        )
        .toList();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceMemorySnapshotProvider.overrideWith(
            (_) async => const DeviceMemorySnapshot(totalRamMb: 4096, availableRamMb: 2048),
          ),
          registryModelsProvider.overrideWith((_) async => seededRecords),
          modelsStorageBytesProvider.overrideWith((_) async => 0),
        ],
        child: const MaterialApp(home: ModelManagerScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Local Models & Benchmark Centre'), findsOneWidget);
    expect(find.text('Qwen 2.5 0.5B Instruct (Q4_K_M)'), findsOneWidget);
    expect(find.text('Gemma 3 1B Instruct (Q4)'), findsOneWidget);
  });
}
