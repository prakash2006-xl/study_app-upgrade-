import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

class FilesystemService {
  static Directory? appDocDir;
  static String? originalPdfsPath;
  static String? importedFilesPath;
  static String? scribblesTempPath;
  static String? voiceNotesPath;
  static String? exportsPath;
  static String? backupsPath;

  static Future<void> initialize() async {
    if (kIsWeb) return; // Web does not support dart:io Directory or path_provider
    appDocDir = await getApplicationDocumentsDirectory();
    final basePath = p.join(appDocDir!.path, 'LearningOS_Data');

    originalPdfsPath = p.join(basePath, 'Original_PDFs');
    importedFilesPath = p.join(basePath, 'Imported_Files');
    scribblesTempPath = p.join(basePath, 'Scribbles_Temp');
    voiceNotesPath = p.join(basePath, 'Voice_Notes');
    exportsPath = p.join(basePath, 'Exports');
    backupsPath = p.join(basePath, 'Backups');

    await _ensureDirectory(basePath);
    await _ensureDirectory(originalPdfsPath!);
    await _ensureDirectory(importedFilesPath!);
    await _ensureDirectory(scribblesTempPath!);
    await _ensureDirectory(voiceNotesPath!);
    await _ensureDirectory(exportsPath!);
    await _ensureDirectory(backupsPath!);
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
}
