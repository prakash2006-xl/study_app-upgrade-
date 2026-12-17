import 'dart:async';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../ai/ai_gateway_models.dart';
import '../filesystem/filesystem_service.dart';
import 'local_runtime_manager.dart';
import 'model_catalog.dart';
import 'model_marketplace_models.dart';

typedef ProgressCallback = void Function(ModelDownloadProgress progress);

class ModelInstallResult {
  final bool success;
  final String? installedPath;
  final String? sha256;
  final int fileSizeBytes;
  final String? error;

  const ModelInstallResult({
    required this.success,
    this.installedPath,
    this.sha256,
    this.fileSizeBytes = 0,
    this.error,
  });
}

/// Manages resumable temporary downloads, publisher authenticity & SHA-256 verification,
/// atomic installation into isolated `LearningOS_Data/Models/`, smoke-testing, rollback,
/// and clean uninstall without touching study documents or databases.
class ModelDownloadManager {
  final http.Client _httpClient;
  final LocalRuntimeAdapter _runtimeAdapter;

  ModelDownloadManager({
    http.Client? httpClient,
    LocalRuntimeAdapter? runtimeAdapter,
  })  : _httpClient = httpClient ?? http.Client(),
        _runtimeAdapter = runtimeAdapter ?? DefaultLocalRuntimeAdapter();

  String _resolvedModelsDir({String? modelsDirOverride}) {
    if (modelsDirOverride != null) return modelsDirOverride;
    if (FilesystemService.modelsPath != null) return FilesystemService.modelsPath!;
    return p.join(Directory.systemTemp.path, 'LearningOS_Data', 'Models');
  }

  File tempPartFileFor(String modelId, {String? modelsDirOverride}) {
    final modelsDir = _resolvedModelsDir(modelsDirOverride: modelsDirOverride);
    return File(p.join(modelsDir, '.tmp', '$modelId.part'));
  }

  File installedFileFor(String modelId, {String? modelsDirOverride}) {
    final modelsDir = _resolvedModelsDir(modelsDirOverride: modelsDirOverride);
    return File(p.join(modelsDir, '$modelId.bin'));
  }

  File backupFileFor(String modelId, {String? modelsDirOverride}) {
    final modelsDir = _resolvedModelsDir(modelsDirOverride: modelsDirOverride);
    return File(p.join(modelsDir, '$modelId.prev'));
  }

  /// Downloads [entry] into temporary `.part` storage supporting HTTP Range resume,
  /// verifies SHA-256 and publisher authenticity, runs a smoke check, and installs
  /// atomically into `Models/`.
  Future<ModelInstallResult> downloadVerifyAndInstall({
    required CatalogModelEntry entry,
    required int deviceRamMb,
    CancellationToken? cancelToken,
    bool pauseOnCancel = true,
    ProgressCallback? onProgress,
    String? modelsDirOverride,
  }) async {
    if (!ModelCatalog.verifyReleaseAuthenticity(entry)) {
      return const ModelInstallResult(
        success: false,
        error: 'Release authenticity verification failed (untrusted publisher or non-HTTPS URL).',
      );
    }

    final compat = ModelCatalog.evaluateCompatibility(entry, totalDeviceRamMb: deviceRamMb);
    if (!compat.isCompatible) {
      return ModelInstallResult(
        success: false,
        error: compat.reason,
      );
    }

    final partFile = tempPartFileFor(entry.id, modelsDirOverride: modelsDirOverride);
    await partFile.parent.create(recursive: true);

    int existingBytes = await partFile.exists() ? await partFile.length() : 0;
    onProgress?.call(
      ModelDownloadProgress(
        modelId: entry.id,
        bytesReceived: existingBytes,
        totalBytes: entry.fileSizeBytes,
        state: DownloadTaskState.downloading,
      ),
    );

    IOSink? sink;
    try {
      final request = http.Request('GET', Uri.parse(entry.downloadUrl));
      if (existingBytes > 0) {
        request.headers['Range'] = 'bytes=$existingBytes-';
      }

      final streamedResponse = await _httpClient.send(request);
      if (streamedResponse.statusCode != 200 && streamedResponse.statusCode != 206) {
        return ModelInstallResult(
          success: false,
          error: 'Download HTTP ${streamedResponse.statusCode}',
        );
      }

      // If server returned 200 instead of 206 Partial Content, start clean from byte 0.
      final bool append = streamedResponse.statusCode == 206 && existingBytes > 0;
      if (!append && await partFile.exists()) {
        await partFile.delete();
        existingBytes = 0;
      }

      final IOSink activeSink = partFile.openWrite(
        mode: append ? FileMode.append : FileMode.write,
      );
      sink = activeSink;
      int received = existingBytes;
      final totalHint = streamedResponse.contentLength != null
          ? existingBytes + streamedResponse.contentLength!
          : entry.fileSizeBytes;

      await for (final chunk in streamedResponse.stream) {
        if (cancelToken?.isCancelled == true) {
          await activeSink.flush();
          await activeSink.close();
          sink = null;
          if (!pauseOnCancel && await partFile.exists()) {
            await partFile.delete();
          }
          onProgress?.call(
            ModelDownloadProgress(
              modelId: entry.id,
              bytesReceived: received,
              totalBytes: totalHint,
              state: pauseOnCancel ? DownloadTaskState.paused : DownloadTaskState.cancelled,
            ),
          );
          return ModelInstallResult(
            success: false,
            error: pauseOnCancel ? 'Download paused cleanly.' : 'Download cancelled.',
          );
        }
        activeSink.add(chunk);
        received += chunk.length;
        onProgress?.call(
          ModelDownloadProgress(
            modelId: entry.id,
            bytesReceived: received,
            totalBytes: totalHint,
            state: DownloadTaskState.downloading,
          ),
        );
      }
      await activeSink.flush();
      await activeSink.close();
      sink = null;
    } catch (e) {
      await sink?.close();
      onProgress?.call(
        ModelDownloadProgress(
          modelId: entry.id,
          bytesReceived: await partFile.exists() ? await partFile.length() : 0,
          totalBytes: entry.fileSizeBytes,
          state: DownloadTaskState.failed,
          error: e.toString(),
        ),
      );
      return ModelInstallResult(success: false, error: 'Download interrupted: $e');
    }

    return verifyAndInstallExistingTempFile(
      entry: entry,
      tempFile: partFile,
      deviceRamMb: deviceRamMb,
      onProgress: onProgress,
      modelsDirOverride: modelsDirOverride,
    );
  }

  /// Verifies SHA-256 checksum & runs a runtime smoke test on [tempFile] before
  /// atomically installing it into `LearningOS_Data/Models/`.
  Future<ModelInstallResult> verifyAndInstallExistingTempFile({
    required CatalogModelEntry entry,
    required File tempFile,
    required int deviceRamMb,
    ProgressCallback? onProgress,
    String? modelsDirOverride,
  }) async {
    onProgress?.call(
      ModelDownloadProgress(
        modelId: entry.id,
        bytesReceived: await tempFile.exists() ? await tempFile.length() : 0,
        totalBytes: entry.fileSizeBytes,
        state: DownloadTaskState.verifying,
      ),
    );

    if (!ModelCatalog.verifyReleaseAuthenticity(entry)) {
      return const ModelInstallResult(
        success: false,
        error: 'Publisher signature or HTTPS check failed.',
      );
    }

    final compat = ModelCatalog.evaluateCompatibility(entry, totalDeviceRamMb: deviceRamMb);
    if (!compat.isCompatible) {
      return ModelInstallResult(success: false, error: compat.reason);
    }

    final computedHash = await FilesystemService.computeFileSha256(tempFile.path);
    if (computedHash == null || computedHash.toLowerCase() != entry.sha256.toLowerCase()) {
      // Corrupt or tampered file MUST be rejected and deleted from temp storage.
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      return ModelInstallResult(
        success: false,
        error: 'Integrity verification failed: SHA-256 mismatch (corrupt download removed).',
      );
    }

    onProgress?.call(
      ModelDownloadProgress(
        modelId: entry.id,
        bytesReceived: await tempFile.length(),
        totalBytes: await tempFile.length(),
        state: DownloadTaskState.testing,
      ),
    );

    final smokeOk = await _runtimeAdapter.runSmokeTest(entry.id, tempFile.path);
    if (!smokeOk) {
      return const ModelInstallResult(
        success: false,
        error: 'Runtime smoke inference check failed before activation.',
      );
    }

    final targetFile = installedFileFor(entry.id, modelsDirOverride: modelsDirOverride);
    final backupFile = backupFileFor(entry.id, modelsDirOverride: modelsDirOverride);
    await targetFile.parent.create(recursive: true);

    if (await targetFile.exists()) {
      await targetFile.copy(backupFile.path);
      await targetFile.delete();
    }

    final moved = await tempFile.rename(targetFile.path);
    final installedLen = await moved.length();

    onProgress?.call(
      ModelDownloadProgress(
        modelId: entry.id,
        bytesReceived: installedLen,
        totalBytes: installedLen,
        state: DownloadTaskState.installed,
      ),
    );

    return ModelInstallResult(
      success: true,
      installedPath: moved.path,
      sha256: computedHash,
      fileSizeBytes: installedLen,
    );
  }

  Future<bool> rollbackModel(String modelId, {String? modelsDirOverride}) async {
    final backupFile = backupFileFor(modelId, modelsDirOverride: modelsDirOverride);
    final targetFile = installedFileFor(modelId, modelsDirOverride: modelsDirOverride);
    if (!await backupFile.exists()) return false;
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await backupFile.rename(targetFile.path);
    return true;
  }

  /// Deletes ONLY model files inside `Models/`; never deletes study documents,
  /// chunks, metadata, quiz history, or SQLite records.
  Future<void> deleteModelArtifacts(
    String modelId, {
    String? explicitLocalPath,
    String? modelsDirOverride,
  }) async {
    final modelsDir = _resolvedModelsDir(modelsDirOverride: modelsDirOverride);
    final candidates = <File>[
      if (explicitLocalPath != null &&
          explicitLocalPath.isNotEmpty &&
          p.isWithin(p.normalize(modelsDir), p.normalize(explicitLocalPath)))
        File(explicitLocalPath),
      installedFileFor(modelId, modelsDirOverride: modelsDirOverride),
      backupFileFor(modelId, modelsDirOverride: modelsDirOverride),
      tempPartFileFor(modelId, modelsDirOverride: modelsDirOverride),
    ];
    for (final file in candidates) {
      if (await file.exists()) {
        await file.delete();
      }
    }
  }

  Future<int> computeModelsStorageBytes({String? modelsDirOverride}) async {
    final modelsDir = Directory(_resolvedModelsDir(modelsDirOverride: modelsDirOverride));
    if (!await modelsDir.exists()) return 0;
    int total = 0;
    await for (final entity in modelsDir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }
}
