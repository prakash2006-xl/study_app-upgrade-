import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import '../../../core/api/ai_gateway_service.dart';
import '../../../core/database/document_repository.dart';
import '../../../core/filesystem/filesystem_service.dart';
import '../../../core/ingestion/document_ingestion_service.dart';
import '../../../core/metadata/metadata_service.dart';

const Set<String> kSupportedLibraryExtensions = {
  'pdf',
  'txt',
  'md',
  'docx',
  'pptx',
  'png',
  'jpg',
  'jpeg',
  'webp',
};

final currentFolderIdProvider = StateProvider<String?>((ref) => null);

final folderNotifierProvider = AsyncNotifierProvider<FolderNotifier, List<Folder>>(() {
  return FolderNotifier();
});

class FolderNotifier extends AsyncNotifier<List<Folder>> {
  @override
  Future<List<Folder>> build() async {
    final parentId = ref.watch(currentFolderIdProvider);
    final repo = await ref.read(documentRepositoryProvider.future);
    final folders = await repo.getFolders(parentId: parentId);
    folders.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return folders;
  }

  Future<void> createFolder(String name) async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final repo = await ref.read(documentRepositoryProvider.future);
      final parentId = ref.read(currentFolderIdProvider);
      final newFolder = Folder(
        id: const Uuid().v4(),
        name: name,
        parentId: parentId,
        createdAt: DateTime.now(),
      );
      await repo.insertFolder(newFolder);
      return build();
    });
  }

  Future<void> deleteFolder(String id) async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final repo = await ref.read(documentRepositoryProvider.future);
      await repo.deleteFolder(id);
      return build();
    });
  }
}

final documentNotifierProvider = AsyncNotifierProvider<DocumentNotifier, List<Document>>(() {
  return DocumentNotifier();
});

class DocumentNotifier extends AsyncNotifier<List<Document>> {
  final AiGatewayService _aiService = AiGatewayService();

  @override
  Future<List<Document>> build() async {
    return _fetchDocuments();
  }

  Future<List<Document>> _fetchDocuments() async {
    final folderId = ref.watch(currentFolderIdProvider);
    final repo = await ref.read(documentRepositoryProvider.future);
    final docs = await repo.getAllDocuments(folderId: folderId);
    docs.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    return docs;
  }

  Future<void> _registerDocumentMetadataSafely(
    Document document, {
    String? folderNameHint,
    bool syncManifestSnapshot = false,
  }) async {
    try {
      final ingestionService = await ref.read(documentIngestionServiceProvider.future);
      await ingestionService.ingestDocument(
        document,
        folderNameHint: folderNameHint,
        syncManifest: syncManifestSnapshot,
      );
    } catch (e) {
      try {
        final metadataService = await ref.read(metadataServiceProvider.future);
        await metadataService.registerImportedDocument(
          document,
          folderNameHint: folderNameHint,
          syncManifestSnapshot: syncManifestSnapshot,
        );
      } catch (metaErr) {
        debugPrint('Metadata/ingestion skipped for ${document.title}: $metaErr ($e)');
      }
    }
  }

  Future<void> _syncManifestSafely() async {
    try {
      final metadataService = await ref.read(metadataServiceProvider.future);
      await metadataService.exportManifestSnapshot();
    } catch (_) {}
  }

  Future<String> importDocument(String title, String filePath) async {
    final docId = const Uuid().v4();
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final repo = await ref.read(documentRepositoryProvider.future);
      final folderId = ref.read(currentFolderIdProvider);
      final storedPath = await FilesystemService.copyToPrivateStorage(
        filePath,
        preferredName: title,
      );
      final ext = p
          .extension(title.isNotEmpty ? title : storedPath)
          .replaceFirst('.', '')
          .toLowerCase();
      final newDoc = Document(
        id: docId,
        title: title,
        filePath: storedPath,
        folderId: folderId,
        addedAt: DateTime.now(),
        fileType: ext.isNotEmpty ? ext : null,
        relativePath: FilesystemService.toRelativePath(storedPath),
        updatedAt: DateTime.now(),
      );

      await repo.insertDocument(newDoc);
      final currentFolder = folderId != null ? await repo.getFolderById(folderId) : null;
      await _registerDocumentMetadataSafely(
        newDoc,
        folderNameHint: currentFolder?.name,
        syncManifestSnapshot: true,
      );

      if (p.extension(storedPath).toLowerCase() == '.pdf') {
        unawaited(
          _aiService.indexDocument(docId, storedPath).timeout(
                const Duration(seconds: 5),
                onTimeout: () => false,
              ),
        );
      }

      return _fetchDocuments();
    });
    return docId;
  }

  Future<void> renameDocument(String id, String newTitle) async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final repo = await ref.read(documentRepositoryProvider.future);
      await repo.updateDocumentTitle(id, newTitle);
      return _fetchDocuments();
    });
  }

  Future<void> moveDocument(String id, String? newFolderId) async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final repo = await ref.read(documentRepositoryProvider.future);
      await repo.updateDocumentFolder(id, newFolderId);
      return _fetchDocuments();
    });
  }

  Future<void> deleteDocument(String id) async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final repo = await ref.read(documentRepositoryProvider.future);
      await repo.deleteDocument(id);
      return _fetchDocuments();
    });
  }
}

class BatchImportSummary {
  final int foldersCreated;
  final int filesImported;
  final int filesSkipped;

  const BatchImportSummary({
    required this.foldersCreated,
    required this.filesImported,
    required this.filesSkipped,
  });
}

extension DocumentNotifierBatchImport on DocumentNotifier {
  static const MethodChannel _safChannel =
      MethodChannel('com.example.personal_learning_os_client/saf_import');

  Future<BatchImportSummary> importMultipleFiles(
    List<({String title, String path})> files, {
    String? targetFolderId,
  }) async {
    if (files.isEmpty) {
      return const BatchImportSummary(foldersCreated: 0, filesImported: 0, filesSkipped: 0);
    }

    final repo = await ref.read(documentRepositoryProvider.future);
    final folderId = targetFolderId ?? ref.read(currentFolderIdProvider);
    int imported = 0;
    int skipped = 0;

    for (final item in files) {
      final ext = p.extension(item.title).replaceFirst('.', '').toLowerCase();
      if (!kSupportedLibraryExtensions.contains(ext)) {
        skipped++;
        continue;
      }
      final docId = const Uuid().v4();
      final storedPath = await FilesystemService.copyToPrivateStorage(
        item.path,
        preferredName: item.title,
      );
      final batchDoc = Document(
        id: docId,
        title: item.title,
        filePath: storedPath,
        folderId: folderId,
        addedAt: DateTime.now(),
        fileType: ext.isNotEmpty ? ext : null,
        relativePath: FilesystemService.toRelativePath(storedPath),
        updatedAt: DateTime.now(),
      );
      await repo.insertDocument(batchDoc);
      await _registerDocumentMetadataSafely(batchDoc, syncManifestSnapshot: false);
      if (ext == 'pdf') {
        unawaited(
          _aiService.indexDocument(docId, storedPath).timeout(
                const Duration(seconds: 5),
                onTimeout: () => false,
              ),
        );
      }
      imported++;
    }

    if (imported > 0) {
      await _syncManifestSafely();
    }

    state = const AsyncValue.loading();
    state = await AsyncValue.guard(_fetchDocuments);
    return BatchImportSummary(
      foldersCreated: 0,
      filesImported: imported,
      filesSkipped: skipped,
    );
  }

  /// Imports a local OS directory tree recursively into Library folders & documents.
  Future<BatchImportSummary> importDirectoryTree(
    String directoryPath, {
    String? parentFolderId,
  }) async {
    final rootDir = Directory(directoryPath);
    if (!await rootDir.exists()) {
      return const BatchImportSummary(foldersCreated: 0, filesImported: 0, filesSkipped: 0);
    }

    final repo = await ref.read(documentRepositoryProvider.future);
    final baseParentId = parentFolderId ?? ref.read(currentFolderIdProvider);

    int foldersCreated = 0;
    int filesImported = 0;
    int filesSkipped = 0;

    Future<void> walk(Directory dir, String? currentParentId) async {
      final folderId = const Uuid().v4();
      final folderName = p.basename(dir.path).isEmpty ? 'Imported Folder' : p.basename(dir.path);
      await repo.insertFolder(
        Folder(
          id: folderId,
          name: folderName,
          parentId: currentParentId,
          createdAt: DateTime.now(),
        ),
      );
      foldersCreated++;

      final List<FileSystemEntity> entities = await dir.list(followLinks: false).toList();
      entities.sort((a, b) => a.path.compareTo(b.path));

      for (final entity in entities) {
        final name = p.basename(entity.path);
        if (name.startsWith('.')) continue;

        if (entity is Directory) {
          await walk(entity, folderId);
        } else if (entity is File) {
          final ext = p.extension(name).replaceFirst('.', '').toLowerCase();
          if (!kSupportedLibraryExtensions.contains(ext)) {
            filesSkipped++;
            continue;
          }
          final docId = const Uuid().v4();
          final storedPath = await FilesystemService.copyToPrivateStorage(
            entity.path,
            preferredName: name,
          );
          final treeDoc = Document(
            id: docId,
            title: name,
            filePath: storedPath,
            folderId: folderId,
            addedAt: DateTime.now(),
            fileType: ext.isNotEmpty ? ext : null,
            relativePath: FilesystemService.toRelativePath(storedPath),
            updatedAt: DateTime.now(),
          );
          await repo.insertDocument(treeDoc);
          await _registerDocumentMetadataSafely(
            treeDoc,
            folderNameHint: folderName,
            syncManifestSnapshot: false,
          );
          if (ext == 'pdf') {
            unawaited(
              _aiService.indexDocument(docId, storedPath).timeout(
                    const Duration(seconds: 5),
                    onTimeout: () => false,
                  ),
            );
          }
          filesImported++;
        }
      }
    }

    await walk(rootDir, baseParentId);
    if (filesImported > 0) {
      await _syncManifestSafely();
    }
    ref.invalidate(folderNotifierProvider);
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(_fetchDocuments);
    return BatchImportSummary(
      foldersCreated: foldersCreated,
      filesImported: filesImported,
      filesSkipped: filesSkipped,
    );
  }

  /// Launches the Android SAF folder picker and imports the copied folder tree.
  Future<BatchImportSummary?> importAndroidSafFolder({String? parentFolderId}) async {
    if (kIsWeb || !Platform.isAndroid) return null;
    final payload = await _safChannel.invokeMapMethod<String, dynamic>('pickAndCopyFolderTree');
    if (payload == null) return null;

    final repo = await ref.read(documentRepositoryProvider.future);
    final baseParentId = parentFolderId ?? ref.read(currentFolderIdProvider);
    final rootName = (payload['rootName'] as String?)?.trim().isNotEmpty == true
        ? payload['rootName'] as String
        : 'Imported Folder';
    final subFolders = (payload['folders'] as List?)?.cast<String>() ?? const [];
    final rawFiles = (payload['files'] as List?) ?? const [];

    final Map<String, String> relPathToFolderId = {};
    final rootId = const Uuid().v4();
    await repo.insertFolder(
      Folder(
        id: rootId,
        name: rootName,
        parentId: baseParentId,
        createdAt: DateTime.now(),
      ),
    );
    relPathToFolderId[''] = rootId;
    int foldersCreated = 1;

    final sortedSubFolders = [...subFolders]..sort((a, b) => a.length.compareTo(b.length));
    for (final rel in sortedSubFolders) {
      final parts = rel.split('/');
      String built = '';
      String parent = rootId;
      for (final part in parts) {
        built = built.isEmpty ? part : '$built/$part';
        if (!relPathToFolderId.containsKey(built)) {
          final id = const Uuid().v4();
          await repo.insertFolder(
            Folder(
              id: id,
              name: part,
              parentId: parent,
              createdAt: DateTime.now(),
            ),
          );
          relPathToFolderId[built] = id;
          foldersCreated++;
        }
        parent = relPathToFolderId[built]!;
      }
    }

    int filesImported = 0;
    for (final entry in rawFiles) {
      if (entry is! Map) continue;
      final name = entry['name']?.toString() ?? '';
      final relFolder = entry['relativeFolder']?.toString() ?? '';
      final localPath = entry['localPath']?.toString() ?? '';
      if (name.isEmpty || localPath.isEmpty) continue;

      final targetFolderId = relPathToFolderId[relFolder] ?? rootId;
      final docId = const Uuid().v4();
      final storedPath = await FilesystemService.copyToPrivateStorage(
        localPath,
        preferredName: name,
      );
      final safExt = p.extension(name).replaceFirst('.', '').toLowerCase();
      final safDoc = Document(
        id: docId,
        title: name,
        filePath: storedPath,
        folderId: targetFolderId,
        addedAt: DateTime.now(),
        fileType: safExt.isNotEmpty ? safExt : null,
        relativePath: FilesystemService.toRelativePath(storedPath),
        updatedAt: DateTime.now(),
      );
      await repo.insertDocument(safDoc);
      await _registerDocumentMetadataSafely(
        safDoc,
        folderNameHint: rootName,
        syncManifestSnapshot: false,
      );

      // Clean up temporary SAF staging copy after storing in private storage.
      try {
        final staged = File(localPath);
        if (staged.path != storedPath && await staged.exists()) {
          await staged.delete();
        }
      } catch (_) {}

      if (p.extension(name).toLowerCase() == '.pdf') {
        unawaited(
          _aiService.indexDocument(docId, storedPath).timeout(
                const Duration(seconds: 5),
                onTimeout: () => false,
              ),
        );
      }
      filesImported++;
    }

    if (filesImported > 0) {
      await _syncManifestSafely();
    }

    ref.invalidate(folderNotifierProvider);
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(_fetchDocuments);
    return BatchImportSummary(
      foldersCreated: foldersCreated,
      filesImported: filesImported,
      filesSkipped: 0,
    );
  }
}
