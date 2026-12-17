import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_learning_os_client/core/database/database_service.dart';
import 'package:personal_learning_os_client/core/database/document_repository.dart';
import 'package:personal_learning_os_client/core/filesystem/filesystem_service.dart';
import 'package:personal_learning_os_client/core/ingestion/document_ingestion_service.dart';
import 'package:personal_learning_os_client/core/ingestion/ocr_engine.dart';
import 'package:personal_learning_os_client/core/metadata/knowledge_manifest_service.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_repository.dart';
import 'package:personal_learning_os_client/core/metadata/metadata_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf_pdf;

class _FakeImageOcrEngine implements OcrEngine {
  final String returnedText;
  _FakeImageOcrEngine(this.returnedText);

  @override
  Future<OcrResult> recognizeImage(String imagePath, {int pageNumber = 1}) async {
    return OcrResult(text: returnedText, performed: true);
  }
}

/// Builds a minimal valid Stored (method 0) ZIP archive for DOCX/PPTX tests.
Uint8List _buildStoredZip(Map<String, String> entries) {
  final out = BytesBuilder();
  final centralDirectory = BytesBuilder();
  int offset = 0;

  for (final entry in entries.entries) {
    final nameBytes = utf8.encode(entry.key);
    final dataBytes = utf8.encode(entry.value);

    // Local File Header (30 bytes + name)
    final lfh = ByteData(30);
    lfh.setUint32(0, 0x04034b50, Endian.little);
    lfh.setUint16(4, 20, Endian.little);
    lfh.setUint16(8, 0, Endian.little); // Stored
    lfh.setUint32(18, dataBytes.length, Endian.little);
    lfh.setUint32(22, dataBytes.length, Endian.little);
    lfh.setUint16(26, nameBytes.length, Endian.little);

    out.add(lfh.buffer.asUint8List());
    out.add(nameBytes);
    out.add(dataBytes);

    // Central Directory Header (46 bytes + name)
    final cdh = ByteData(46);
    cdh.setUint32(0, 0x02014b50, Endian.little);
    cdh.setUint16(4, 20, Endian.little);
    cdh.setUint16(6, 20, Endian.little);
    cdh.setUint16(10, 0, Endian.little); // Stored
    cdh.setUint32(20, dataBytes.length, Endian.little);
    cdh.setUint32(24, dataBytes.length, Endian.little);
    cdh.setUint16(28, nameBytes.length, Endian.little);
    cdh.setUint32(42, offset, Endian.little);

    centralDirectory.add(cdh.buffer.asUint8List());
    centralDirectory.add(nameBytes);

    offset += 30 + nameBytes.length + dataBytes.length;
  }

  final cdBytes = centralDirectory.toBytes();
  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054b50, Endian.little);
  eocd.setUint16(8, entries.length, Endian.little);
  eocd.setUint16(10, entries.length, Endian.little);
  eocd.setUint32(12, cdBytes.length, Endian.little);
  eocd.setUint32(16, offset, Endian.little);

  out.add(cdBytes);
  out.add(eocd.buffer.asUint8List());
  return out.toBytes();
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  late DocumentRepository docRepo;
  late MetadataRepository metaRepo;
  late MetadataService metadataService;
  late DocumentIngestionService ingestionService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('study_mastery_phase3_');
    FilesystemService.dataBasePath = tempDir.path;
    FilesystemService.originalPdfsPath = p.join(tempDir.path, 'Original_PDFs');
    FilesystemService.importedFilesPath = p.join(tempDir.path, 'Imported_Files');
    FilesystemService.backupsPath = p.join(tempDir.path, 'Backups');
    FilesystemService.manifestPath = p.join(tempDir.path, 'manifest.json');
    await Directory(FilesystemService.originalPdfsPath!).create(recursive: true);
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
    final manifestService = KnowledgeManifestService(metaRepo);
    metadataService = MetadataService(
      repository: metaRepo,
      manifestService: manifestService,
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

  test('Validates files, rejects empty/unsupported, and ingests streamed Markdown with citations', () async {
    final emptyFile = File(p.join(FilesystemService.importedFilesPath!, 'empty.txt'))..createSync();
    final emptyValidation = await ingestionService.validateDocumentFile(emptyFile.path);
    expect(emptyValidation.isValid, isFalse);

    final badExt = File(p.join(FilesystemService.importedFilesPath!, 'script.exe'))..writeAsStringSync('bin');
    expect((await ingestionService.validateDocumentFile(badExt.path)).isValid, isFalse);

    final mdContent = [
      '# Thermodynamics',
      'Thermodynamics studies heat, work, and entropy in physical systems.',
      'G = H - T * S',
      'Law | Description | Conservation',
      'First | Energy conserved | Yes',
      ...List.generate(10, (i) => 'Detailed entropy derivation step $i regarding microstates.'),
      '---',
      '## Quantum Mechanics',
      'Quantum wave frequency and photon energy govern atomic orbitals.',
      'E = h * f',
    ].join('\n');

    final mdFile = File(p.join(FilesystemService.importedFilesPath!, 'physics_notes.md'))
      ..writeAsStringSync(mdContent);
    final doc = Document(
      id: 'doc-md-1',
      title: 'physics_notes.md',
      filePath: mdFile.path,
      addedAt: DateTime.now(),
    );
    await docRepo.insertDocument(doc);

    final outcome = await ingestionService.ingestDocument(doc, batchSize: 1);
    expect(outcome.success, isTrue);
    expect(outcome.pagesProcessed, 2);
    expect(outcome.chunksCreated, greaterThanOrEqualTo(2));
    expect(outcome.classification, isNotNull);
    expect(outcome.classification!.predictedSubject, 'Physics');
    expect(outcome.classification!.predictedTopics.length, greaterThanOrEqualTo(2));

    // Offline FTS5 / keyword search returns accurate page numbers
    final hits = await ingestionService.searchOffline('photon');
    expect(hits, isNotEmpty);
    expect(hits.first.documentId, 'doc-md-1');
    expect(hits.first.pageNumber, 2);
  });

  test('Extracts DOCX tables/headings and PPTX slide-numbered decks accurately', () async {
    final docxBytes = _buildStoredZip({
      'word/document.xml': '''
        <w:document>
          <w:body>
            <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Unit 2 Neural Networks</w:t></w:r></w:p>
            <w:p><w:r><w:t>Gradient descent and backpropagation optimize neural network weights across epochs.</w:t></w:r></w:p>
            <w:tbl><w:tr><w:tc><w:p><w:r><w:t>Layer</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>Activation</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
            <w:p><w:r><w:br w:type="page"/></w:r></w:p>
            <w:p><w:r><w:t>Regularization prevents overfitting on training datasets.</w:t></w:r></w:p>
          </w:body>
        </w:document>
      ''',
    });
    final docxFile = File(p.join(FilesystemService.importedFilesPath!, 'ml_module.docx'))
      ..writeAsBytesSync(docxBytes);
    final docxDoc = Document(
      id: 'doc-docx-1',
      title: 'ml_module.docx',
      filePath: docxFile.path,
      addedAt: DateTime.now(),
    );
    await docRepo.insertDocument(docxDoc);

    final docxOutcome = await ingestionService.ingestDocument(docxDoc);
    expect(docxOutcome.success, isTrue);
    expect(docxOutcome.pagesProcessed, 2);
    expect(docxOutcome.classification!.predictedSubject, 'Machine Learning');
    expect(docxOutcome.classification!.predictedUnit, 'Unit 2 Neural Networks');

    final regHits = await ingestionService.searchOffline('overfitting', documentId: 'doc-docx-1');
    expect(regHits, isNotEmpty);
    expect(regHits.first.pageNumber, 2);

    final pptxBytes = _buildStoredZip({
      'ppt/slides/slide1.xml':
          '<p:sld><p:cSld><p:spTree><a:t>Binary Trees</a:t><a:t>Traversal takes O(n) time.</a:t></p:spTree></p:cSld></p:sld>',
      'ppt/slides/slide2.xml':
          '<p:sld><p:cSld><p:spTree><a:t>Dijkstra Algorithm</a:t><a:t>Shortest path on weighted graph.</a:t></p:spTree></p:cSld></p:sld>',
    });
    final pptxFile = File(p.join(FilesystemService.importedFilesPath!, 'algorithms_deck.pptx'))
      ..writeAsBytesSync(pptxBytes);
    final pptxDoc = Document(
      id: 'doc-pptx-1',
      title: 'algorithms_deck.pptx',
      filePath: pptxFile.path,
      addedAt: DateTime.now(),
    );
    await docRepo.insertDocument(pptxDoc);

    final pptxOutcome = await ingestionService.ingestDocument(pptxDoc);
    expect(pptxOutcome.success, isTrue);
    expect(pptxOutcome.pagesProcessed, 2);
    expect(pptxOutcome.classification!.docType, 'slides');

    final slideHits = await ingestionService.searchOffline('Dijkstra', documentId: 'doc-pptx-1');
    expect(slideHits, isNotEmpty);
    expect(slideHits.first.pageNumber, 2);
  });

  test('Extracts multi-page digital PDF in batches and applies conditional OCR to image notes', () async {
    final pdfDoc = sf_pdf.PdfDocument();
    final font = sf_pdf.PdfStandardFont(sf_pdf.PdfFontFamily.helvetica, 14);
    pdfDoc.pages.add().graphics.drawString(
      'Database Normalization and SQL\nPrimary keys enforce uniqueness in relational tables.',
      font,
      bounds: const ui.Rect.fromLTWH(20, 20, 500, 100),
    );
    pdfDoc.pages.add().graphics.drawString(
      'Deadlock Prevention\nOperating systems schedule process threads and cache memory.',
      font,
      bounds: const ui.Rect.fromLTWH(20, 20, 500, 100),
    );
    final pdfBytes = await pdfDoc.save();
    pdfDoc.dispose();

    final pdfFile = File(p.join(FilesystemService.originalPdfsPath!, 'systems.pdf'))
      ..writeAsBytesSync(pdfBytes);
    final storedDoc = Document(
      id: 'doc-pdf-1',
      title: 'systems.pdf',
      filePath: pdfFile.path,
      addedAt: DateTime.now(),
    );
    await docRepo.insertDocument(storedDoc);

    final pdfOutcome = await ingestionService.ingestDocument(storedDoc, batchSize: 1);
    expect(pdfOutcome.success, isTrue);
    expect(pdfOutcome.pagesProcessed, 2);
    expect(pdfOutcome.chunksCreated, greaterThanOrEqualTo(2));
    expect(pdfOutcome.classification!.predictedSubject, 'Computer Science');

    final deadlockHits = await ingestionService.searchOffline('Deadlock', documentId: 'doc-pdf-1');
    expect(deadlockHits, isNotEmpty);
    expect(deadlockHits.first.pageNumber, 2);

    // Image note triggers conditional OCR
    final imgFile = File(p.join(FilesystemService.importedFilesPath!, 'board_photo.png'))
      ..writeAsBytesSync([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    final imgDoc = Document(
      id: 'doc-img-1',
      title: 'board_photo.png',
      filePath: imgFile.path,
      addedAt: DateTime.now(),
    );
    await docRepo.insertDocument(imgDoc);

    final ocrOutcome = await ingestionService.ingestDocument(
      imgDoc,
      ocrEngineOverride: _FakeImageOcrEngine(
        'Newton Law of Motion\nForce equals mass times acceleration F = m * a',
      ),
    );
    expect(ocrOutcome.success, isTrue);
    expect(ocrOutcome.usedOcr, isTrue);
    expect(ocrOutcome.requiresReview, isTrue); // Short image text -> flagged for user confirmation

    final ocrHits = await ingestionService.searchOffline('acceleration', documentId: 'doc-img-1');
    expect(ocrHits, isNotEmpty);
    expect(ocrHits.first.pageNumber, 1);

    final latestJob = await ingestionService.getLatestJobForDocument('doc-img-1');
    expect(latestJob, isNotNull);
    expect(latestJob!.state, 'needs_review');
  });
}
