import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import 'database_provider.dart';

class Folder {
  final String id;
  final String name;
  final String? parentId;
  final DateTime createdAt;

  Folder({
    required this.id,
    required this.name,
    this.parentId,
    required this.createdAt,
  });

  factory Folder.fromMap(Map<String, dynamic> map) {
    return Folder(
      id: map['id'],
      name: map['name'],
      parentId: map['parent_id'],
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'parent_id': parentId,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }
}

class Document {
  final String id;
  final String title;
  final String filePath;
  final String? folderId;
  final DateTime addedAt;
  final DateTime? lastOpenedAt;
  final String? fileType;
  final String? contentHash;
  final String? relativePath;
  final int pageCount;
  final String extractionStatus;
  final String indexingStatus;
  final DateTime? updatedAt;

  Document({
    required this.id,
    required this.title,
    required this.filePath,
    this.folderId,
    required this.addedAt,
    this.lastOpenedAt,
    this.fileType,
    this.contentHash,
    this.relativePath,
    this.pageCount = 0,
    this.extractionStatus = 'pending',
    this.indexingStatus = 'pending',
    this.updatedAt,
  });

  Document copyWith({
    String? title,
    String? filePath,
    String? folderId,
    DateTime? lastOpenedAt,
    String? fileType,
    String? contentHash,
    String? relativePath,
    int? pageCount,
    String? extractionStatus,
    String? indexingStatus,
    DateTime? updatedAt,
  }) {
    return Document(
      id: id,
      title: title ?? this.title,
      filePath: filePath ?? this.filePath,
      folderId: folderId ?? this.folderId,
      addedAt: addedAt,
      lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
      fileType: fileType ?? this.fileType,
      contentHash: contentHash ?? this.contentHash,
      relativePath: relativePath ?? this.relativePath,
      pageCount: pageCount ?? this.pageCount,
      extractionStatus: extractionStatus ?? this.extractionStatus,
      indexingStatus: indexingStatus ?? this.indexingStatus,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory Document.fromMap(Map<String, dynamic> map) {
    return Document(
      id: map['id'] as String,
      title: map['title'] as String,
      filePath: map['file_path'] as String,
      folderId: map['folder_id'] as String?,
      addedAt: DateTime.fromMillisecondsSinceEpoch(map['added_at'] as int),
      lastOpenedAt: map['last_opened_at'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['last_opened_at'] as int)
          : null,
      fileType: map['file_type'] as String?,
      contentHash: map['content_hash'] as String?,
      relativePath: map['relative_path'] as String?,
      pageCount: (map['page_count'] as int?) ?? 0,
      extractionStatus: (map['extraction_status'] as String?) ?? 'pending',
      indexingStatus: (map['indexing_status'] as String?) ?? 'pending',
      updatedAt: map['updated_at'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int)
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'file_path': filePath,
      'folder_id': folderId,
      'added_at': addedAt.millisecondsSinceEpoch,
      'last_opened_at': lastOpenedAt?.millisecondsSinceEpoch,
      'file_type': fileType,
      'content_hash': contentHash,
      'relative_path': relativePath,
      'page_count': pageCount,
      'extraction_status': extractionStatus,
      'indexing_status': indexingStatus,
      'updated_at': (updatedAt ?? addedAt).millisecondsSinceEpoch,
    };
  }
}

class DocumentRepository {
  final Database _db;
  Set<String>? _documentColumns;

  DocumentRepository(this._db);

  Future<Set<String>> _getDocumentColumns() async {
    if (_documentColumns != null) return _documentColumns!;
    final info = await _db.rawQuery('PRAGMA table_info(documents)');
    _documentColumns = info.map((row) => row['name'] as String).toSet();
    return _documentColumns!;
  }

  Future<void> insertDocument(Document document) async {
    final columns = await _getDocumentColumns();
    final map = document.toMap()..removeWhere((key, _) => !columns.contains(key));
    await _db.insert(
      'documents',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateDocumentTitle(String id, String newTitle) async {
    await _db.update(
      'documents',
      {'title': newTitle},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> updateDocumentFolder(String id, String? newFolderId) async {
    await _db.update(
      'documents',
      {'folder_id': newFolderId},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<Document>> getAllDocuments({String? folderId}) async {
    final List<Map<String, dynamic>> maps = await _db.query(
      'documents',
      where: folderId == null ? 'folder_id IS NULL' : 'folder_id = ?',
      whereArgs: folderId == null ? [] : [folderId],
    );
    return List.generate(maps.length, (i) {
      return Document.fromMap(maps[i]);
    });
  }

  Future<List<Document>> getAllDocumentsAcrossFolders() async {
    final List<Map<String, dynamic>> maps = await _db.query('documents', orderBy: 'added_at DESC');
    return maps.map(Document.fromMap).toList();
  }

  Future<Document?> getDocumentById(String id) async {
    final List<Map<String, dynamic>> maps = await _db.query(
      'documents',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return Document.fromMap(maps.first);
  }

  Future<void> insertFolder(Folder folder) async {
    await _db.insert(
      'folders',
      folder.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Folder>> getFolders({String? parentId}) async {
    final List<Map<String, dynamic>> maps = await _db.query(
      'folders',
      where: parentId == null ? 'parent_id IS NULL' : 'parent_id = ?',
      whereArgs: parentId == null ? [] : [parentId],
    );
    return List.generate(maps.length, (i) {
      return Folder.fromMap(maps[i]);
    });
  }

  Future<Folder?> getFolderById(String id) async {
    final List<Map<String, dynamic>> maps = await _db.query(
      'folders',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return Folder.fromMap(maps.first);
  }

  Future<void> deleteFolder(String folderId) async {
    await _db.delete('folders', where: 'id = ?', whereArgs: [folderId]);
  }

  Future<void> deleteDocument(String id) async {
    await _db.delete('documents', where: 'id = ?', whereArgs: [id]);
  }
}

final documentRepositoryProvider = FutureProvider<DocumentRepository>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  return DocumentRepository(db);
});
