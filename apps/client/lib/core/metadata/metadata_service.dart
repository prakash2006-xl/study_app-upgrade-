import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../database/document_repository.dart';
import '../filesystem/filesystem_service.dart';
import 'knowledge_manifest_service.dart';
import 'metadata_models.dart';
import 'metadata_repository.dart';

class MetadataService {
  final MetadataRepository repository;
  final KnowledgeManifestService manifestService;

  MetadataService({
    required this.repository,
    required this.manifestService,
  });

  /// Registers content hash, relative storage path, default permissions, initial version,
  /// and initial topic discovery for a newly imported or updated document.
  Future<DocumentMetadataBundle?> registerImportedDocument(
    Document document, {
    String? folderNameHint,
    bool autoDiscoverTopics = true,
    bool syncManifestSnapshot = true,
    File? manifestFileOverride,
  }) async {
    final ext = p
        .extension(document.title.isNotEmpty ? document.title : document.filePath)
        .replaceFirst('.', '')
        .toLowerCase();
    final contentHash = await FilesystemService.computeFileSha256(document.filePath);
    final relativePath = FilesystemService.toRelativePath(document.filePath);

    await repository.updateDocumentMetadataFields(
      documentId: document.id,
      fileType: ext.isNotEmpty ? ext : document.fileType,
      contentHash: contentHash ?? document.contentHash,
      relativePath: relativePath,
    );

    if (contentHash != null && contentHash.isNotEmpty) {
      await repository.recordDocumentVersion(
        documentId: document.id,
        contentHash: contentHash,
        relativePath: relativePath,
      );
    }

    await repository.setDocumentPermissions(
      documentId: document.id,
      allowLocalAi: true,
      allowCloudAi: false,
    );

    if (autoDiscoverTopics) {
      final updatedDoc = document.copyWith(
        fileType: ext.isNotEmpty ? ext : document.fileType,
        contentHash: contentHash ?? document.contentHash,
        relativePath: relativePath,
      );
      await repository.autoDiscoverMetadataForDocument(
        updatedDoc,
        folderNameHint: folderNameHint,
      );
    }

    if (syncManifestSnapshot) {
      final target = manifestFileOverride ?? _defaultManifestFile();
      if (target != null) {
        await manifestService.rebuildManifestFile(target);
      }
    }

    return repository.getDocumentMetadataBundle(document.id);
  }

  Future<DocumentMetadataBundle?> inspectDocument(String documentId) {
    return repository.getDocumentMetadataBundle(documentId);
  }

  Future<List<DocumentMetadataBundle>> searchMetadata(String query) {
    return repository.searchMetadata(query);
  }

  Future<List<DuplicateDocumentGroup>> detectDuplicates() {
    return repository.detectDuplicates();
  }

  Future<List<StaleDocumentFinding>> detectStaleMetadata({String? baseDirOverride}) {
    return repository.findStaleDocuments(baseDirOverride: baseDirOverride);
  }

  Future<List<Map<String, dynamic>>> getAiAuthorizedMetadata({
    required bool forCloudAi,
  }) {
    return repository.getAuthorizedMetadataSummaries(forCloudAi: forCloudAi);
  }

  Future<File?> exportManifestSnapshot({
    File? targetFileOverride,
    String? baseDirOverride,
  }) async {
    final target = targetFileOverride ?? _defaultManifestFile();
    if (target == null) return null;
    return manifestService.rebuildManifestFile(
      target,
      baseDirOverride: baseDirOverride,
    );
  }

  Future<ManifestSyncReport> checkManifestSync({File? targetFileOverride}) async {
    final target = targetFileOverride ?? _defaultManifestFile();
    if (target == null) {
      final docs = await repository.database.query('documents', columns: ['id']);
      final topics = await repository.database.query('topics', columns: ['id']);
      return ManifestSyncReport(
        state: ManifestSyncState.manifestMissing,
        summary: 'Filesystem directory unavailable on this platform.',
        databaseDocumentCount: docs.length,
        manifestDocumentCount: 0,
        databaseTopicCount: topics.length,
        manifestTopicCount: 0,
      );
    }
    return manifestService.checkSynchronization(target);
  }

  File? _defaultManifestFile() {
    if (kIsWeb) return null;
    final path = FilesystemService.manifestPath;
    if (path == null || path.isEmpty) return null;
    return File(path);
  }
}

final metadataServiceProvider = FutureProvider<MetadataService>((ref) async {
  final repo = await ref.watch(metadataRepositoryProvider.future);
  final manifest = await ref.watch(knowledgeManifestServiceProvider.future);
  return MetadataService(repository: repo, manifestService: manifest);
});
