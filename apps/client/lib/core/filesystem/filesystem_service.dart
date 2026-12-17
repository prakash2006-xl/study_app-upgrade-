import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

class FilesystemService {
  static Directory? appDocDir;
  static String? dataBasePath;
  static String? originalPdfsPath;
  static String? importedFilesPath;
  static String? scribblesTempPath;
  static String? voiceNotesPath;
  static String? exportsPath;
  static String? backupsPath;
  static String? manifestPath;
  static String? modelsPath;
  static String? modelsTempPath;

  static Future<void> initialize() async {
    if (kIsWeb) return; // Web does not support dart:io Directory or path_provider
    appDocDir = await getApplicationDocumentsDirectory();
    final basePath = p.join(appDocDir!.path, 'LearningOS_Data');
    dataBasePath = basePath;

    originalPdfsPath = p.join(basePath, 'Original_PDFs');
    importedFilesPath = p.join(basePath, 'Imported_Files');
    scribblesTempPath = p.join(basePath, 'Scribbles_Temp');
    voiceNotesPath = p.join(basePath, 'Voice_Notes');
    exportsPath = p.join(basePath, 'Exports');
    backupsPath = p.join(basePath, 'Backups');
    manifestPath = p.join(basePath, 'manifest.json');
    modelsPath = p.join(basePath, 'Models');
    modelsTempPath = p.join(modelsPath!, '.tmp');

    await _ensureDirectory(basePath);
    await _ensureDirectory(originalPdfsPath!);
    await _ensureDirectory(importedFilesPath!);
    await _ensureDirectory(scribblesTempPath!);
    await _ensureDirectory(voiceNotesPath!);
    await _ensureDirectory(exportsPath!);
    await _ensureDirectory(backupsPath!);
    await _ensureDirectory(modelsPath!);
    await _ensureDirectory(modelsTempPath!);
  }

  /// Copies an imported file into app-managed private storage so originals are
  /// never mutated or lost when temporary OS picker caches expire.
  static Future<String> copyToPrivateStorage(String sourcePath, {String? preferredName}) async {
    if (kIsWeb) return sourcePath;
    if (appDocDir == null) {
      await initialize();
    }
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      return sourcePath;
    }

    final fileName = preferredName ?? p.basename(sourcePath);
    final ext = p.extension(fileName).toLowerCase();
    final targetDirPath = ext == '.pdf' ? originalPdfsPath : importedFilesPath;
    if (targetDirPath == null) return sourcePath;

    await _ensureDirectory(targetDirPath);

    // Avoid re-copying if already inside our private storage directory.
    if (p.isWithin(targetDirPath, sourcePath)) {
      return sourcePath;
    }

    final safeBase = fileName.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
    final uniqueName = '${const Uuid().v4().substring(0, 8)}_$safeBase';
    final destPath = p.join(targetDirPath, uniqueName);
    await sourceFile.copy(destPath);
    return destPath;
  }

  static Future<void> _ensureDirectory(String path) async {
    final dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
  }

  /// Converts an application-managed file path into a safe POSIX relative path
  /// under LearningOS_Data so manifests never leak machine-specific absolute paths.
  static String toRelativePath(String filePath, {String? baseDirOverride}) {
    if (filePath.trim().isEmpty) return '';
    final normalizedInput = filePath.replaceAll('\\', '/').trim();
    final baseDir = baseDirOverride ?? dataBasePath;

    if (baseDir != null && baseDir.isNotEmpty) {
      final normalizedBase = p.normalize(baseDir);
      final normalizedPath = p.normalize(filePath);
      if (p.isWithin(normalizedBase, normalizedPath)) {
        return p.relative(normalizedPath, from: normalizedBase).replaceAll('\\', '/');
      }
    }

    if (isSafeRelativePath(normalizedInput)) {
      return p.posix.normalize(normalizedInput);
    }

    // Fallback: never emit host root paths; scope under Imported_Files by filename.
    final baseName = p.basename(filePath).replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
    return 'Imported_Files/$baseName';
  }

  /// Validates that a relative path contains no leading root, drive prefix, or traversal segments.
  static bool isSafeRelativePath(String relativePath) {
    final trimmed = relativePath.trim().replaceAll('\\', '/');
    if (trimmed.isEmpty) return false;
    if (trimmed.startsWith('/')) return false;
    if (RegExp(r'^[a-zA-Z]:').hasMatch(trimmed)) return false;
    final segments = trimmed.split('/');
    if (segments.any((s) => s == '..' || s == '.')) return false;
    return true;
  }

  /// Resolves a validated relative reference against LearningOS_Data (or [baseDirOverride]).
  static String? resolveRelativePath(String? relativePath, {String? baseDirOverride}) {
    if (relativePath == null || !isSafeRelativePath(relativePath)) return null;
    final baseDir = baseDirOverride ?? dataBasePath;
    if (baseDir == null || baseDir.isEmpty) return null;
    final candidate = p.normalize(p.joinAll([baseDir, ...relativePath.replaceAll('\\', '/').split('/')]));
    if (!p.isWithin(p.normalize(baseDir), candidate)) return null;
    return candidate;
  }

  /// Streams a file to compute its SHA-256 hex digest without loading large files into RAM.
  static Future<String?> computeFileSha256(String filePath) async {
    if (kIsWeb || filePath.trim().isEmpty) return null;
    final file = File(filePath);
    if (!await file.exists()) return null;
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }
}
