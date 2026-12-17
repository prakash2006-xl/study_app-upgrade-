import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'ingestion_models.dart';
import 'ocr_engine.dart';

const Set<String> kIngestionSupportedExtensions = {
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

class DocumentValidators {
  /// Default 100 MB safety cap to prevent unbounded memory spikes on malformed files.
  static const int defaultMaxFileSizeBytes = 100 * 1024 * 1024;

  static Future<DocumentValidationResult> validateFile(
    String filePath, {
    int maxBytes = defaultMaxFileSizeBytes,
  }) async {
    final ext = p.extension(filePath).replaceFirst('.', '').toLowerCase();
    if (!kIngestionSupportedExtensions.contains(ext)) {
      return DocumentValidationResult(
        isValid: false,
        extension: ext,
        fileSizeBytes: 0,
        error: 'Unsupported document type: .$ext',
      );
    }

    final file = File(filePath);
    if (!await file.exists()) {
      return DocumentValidationResult(
        isValid: false,
        extension: ext,
        fileSizeBytes: 0,
        error: 'File does not exist at $filePath',
      );
    }

    final size = await file.length();
    if (size <= 0) {
      return DocumentValidationResult(
        isValid: false,
        extension: ext,
        fileSizeBytes: 0,
        error: 'Document file is empty (0 bytes).',
      );
    }

    if (size > maxBytes) {
      return DocumentValidationResult(
        isValid: false,
        extension: ext,
        fileSizeBytes: size,
        error: 'File exceeds maximum allowed size (${(size / (1024 * 1024)).toStringAsFixed(1)} MB).',
      );
    }

    return DocumentValidationResult(
      isValid: true,
      extension: ext,
      fileSizeBytes: size,
    );
  }
}

typedef BatchSegmentsCallback = Future<void> Function(
  List<ExtractedPageSegment> batch,
  int processedPages,
  int? totalPagesHint,
);

class ExtractionSummary {
  final int totalPages;
  final Map<String, String> metadata;
  final List<String> warnings;
  final bool usedOcr;

  const ExtractionSummary({
    required this.totalPages,
    this.metadata = const {},
    this.warnings = const [],
    this.usedOcr = false,
  });
}

/// Extracts structured text, headings, tables, formulas, and page/slide numbers in batches
/// so large documents are persisted progressively without retaining all text in RAM.
class DocumentExtractor {
  final OcrEngine ocrEngine;

  DocumentExtractor({OcrEngine? ocrEngine}) : ocrEngine = ocrEngine ?? PlatformOcrEngine();

  Future<ExtractionSummary> extractInBatches({
    required String filePath,
    required String fileType,
    required BatchSegmentsCallback onBatch,
    int batchSize = 5,
  }) async {
    switch (fileType.toLowerCase()) {
      case 'pdf':
        return _extractPdf(filePath, onBatch: onBatch, batchSize: batchSize);
      case 'txt':
      case 'md':
        return _extractTextStream(filePath, onBatch: onBatch, batchSize: batchSize);
      case 'docx':
        return _extractDocx(filePath, onBatch: onBatch, batchSize: batchSize);
      case 'pptx':
        return _extractPptx(filePath, onBatch: onBatch, batchSize: batchSize);
      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'webp':
        return _extractImage(filePath, onBatch: onBatch);
      default:
        throw UnsupportedError('Unsupported file format for extraction: $fileType');
    }
  }

  Future<ExtractionSummary> _extractPdf(
    String filePath, {
    required BatchSegmentsCallback onBatch,
    required int batchSize,
  }) async {
    final bytes = await File(filePath).readAsBytes();
    final PdfDocument pdfDoc = PdfDocument(inputBytes: bytes);
    final warnings = <String>[];
    final metadata = <String, String>{};
    int emptyPages = 0;

    try {
      final info = pdfDoc.documentInformation;
      if (info.title.trim().isNotEmpty) metadata['title'] = info.title.trim();
      if (info.author.trim().isNotEmpty) metadata['author'] = info.author.trim();
      if (info.subject.trim().isNotEmpty) metadata['subject'] = info.subject.trim();

      final totalPages = pdfDoc.pages.count;
      final extractor = PdfTextExtractor(pdfDoc);
      final batch = <ExtractedPageSegment>[];

      for (int pageIdx = 0; pageIdx < totalPages; pageIdx++) {
        String rawText = '';
        try {
          rawText = extractor.extractText(startPageIndex: pageIdx, endPageIndex: pageIdx);
        } catch (e) {
          warnings.add('Page ${pageIdx + 1} extraction error: $e');
        }

        final trimmed = rawText.trim();
        if (trimmed.length < 20) {
          emptyPages++;
        }

        final analyzed = _analyzeTextSignals(trimmed);
        batch.add(
          ExtractedPageSegment(
            pageNumber: pageIdx + 1,
            heading: analyzed.heading,
            text: trimmed,
            tables: analyzed.tables,
            formulas: analyzed.formulas,
          ),
        );

        if (batch.length >= batchSize || pageIdx == totalPages - 1) {
          await onBatch(List<ExtractedPageSegment>.from(batch), pageIdx + 1, totalPages);
          batch.clear();
        }
      }

      if (emptyPages > 0) {
        warnings.add(
          '$emptyPages of $totalPages page(s) contained sparse/scanned text and may require OCR for full text search.',
        );
      }

      return ExtractionSummary(
        totalPages: totalPages,
        metadata: metadata,
        warnings: warnings,
      );
    } finally {
      pdfDoc.dispose();
    }
  }

  Future<ExtractionSummary> _extractTextStream(
    String filePath, {
    required BatchSegmentsCallback onBatch,
    required int batchSize,
  }) async {
    const int linesPerSegment = 80;
    final lineBuffer = <String>[];
    final batch = <ExtractedPageSegment>[];
    int pageNum = 0;
    String? activeHeading;

    Future<void> flushLines() async {
      if (lineBuffer.isEmpty) return;
      pageNum++;
      final blockText = lineBuffer.join('\n').trim();
      lineBuffer.clear();
      final analyzed = _analyzeTextSignals(blockText);
      if (analyzed.heading != null) {
        activeHeading = analyzed.heading;
      }
      batch.add(
        ExtractedPageSegment(
          pageNumber: pageNum,
          heading: analyzed.heading ?? activeHeading,
          text: blockText,
          tables: analyzed.tables,
          formulas: analyzed.formulas,
        ),
      );
      if (batch.length >= batchSize) {
        await onBatch(List<ExtractedPageSegment>.from(batch), pageNum, null);
        batch.clear();
      }
    }

    final stream = File(filePath)
        .openRead()
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final line in stream) {
      if (line.trim() == '---' && lineBuffer.length >= 10) {
        await flushLines();
        continue;
      }
      lineBuffer.add(line);
      if (lineBuffer.length >= linesPerSegment) {
        await flushLines();
      }
    }

    await flushLines();
    if (batch.isNotEmpty) {
      await onBatch(List<ExtractedPageSegment>.from(batch), pageNum, pageNum);
      batch.clear();
    }

    return ExtractionSummary(totalPages: pageNum);
  }

  Future<ExtractionSummary> _extractDocx(
    String filePath, {
    required BatchSegmentsCallback onBatch,
    required int batchSize,
  }) async {
    final entries = await _ZipCentralDirectoryReader.readEntries(
      filePath,
      filter: (name) => name == 'word/document.xml',
    );
    final xmlBytes = entries['word/document.xml'];
    if (xmlBytes == null) {
      throw const FormatException('DOCX archive does not contain word/document.xml.');
    }

    final xmlStr = utf8.decode(xmlBytes, allowMalformed: true);
    final extractedTables = _extractOoxmlTables(xmlStr, cellTag: 'w:t');
    final paragraphs = _extractDocxParagraphs(xmlStr);

    const int paragraphsPerPage = 25;
    int pageNum = 0;
    final currentLines = <String>[];
    String? activeHeading;
    final batch = <ExtractedPageSegment>[];

    Future<void> flushSection({bool includeTables = false}) async {
      if (currentLines.isEmpty && !includeTables) return;
      pageNum++;
      final text = currentLines.join('\n').trim();
      currentLines.clear();
      final signals = _analyzeTextSignals(text);
      batch.add(
        ExtractedPageSegment(
          pageNumber: pageNum,
          heading: activeHeading ?? signals.heading,
          text: text,
          tables: includeTables ? extractedTables : signals.tables,
          formulas: signals.formulas,
        ),
      );
      if (batch.length >= batchSize) {
        await onBatch(List<ExtractedPageSegment>.from(batch), pageNum, null);
        batch.clear();
      }
    }

    for (final para in paragraphs) {
      if (para.isPageBreak && currentLines.isNotEmpty) {
        await flushSection();
      }
      if (para.isHeading) {
        activeHeading = para.text;
      }
      if (para.text.trim().isNotEmpty) {
        currentLines.add(para.isHeading ? '# ${para.text}' : para.text);
      }
      if (currentLines.length >= paragraphsPerPage) {
        await flushSection();
      }
    }

    await flushSection(includeTables: extractedTables.isNotEmpty);
    if (batch.isNotEmpty) {
      await onBatch(List<ExtractedPageSegment>.from(batch), pageNum, pageNum);
      batch.clear();
    }

    return ExtractionSummary(totalPages: pageNum == 0 ? 1 : pageNum);
  }

  Future<ExtractionSummary> _extractPptx(
    String filePath, {
    required BatchSegmentsCallback onBatch,
    required int batchSize,
  }) async {
    final slidePattern = RegExp(r'^ppt/slides/slide(\d+)\.xml$');
    final entries = await _ZipCentralDirectoryReader.readEntries(
      filePath,
      filter: (name) => slidePattern.hasMatch(name),
    );

    if (entries.isEmpty) {
      throw const FormatException('PPTX archive does not contain slide XML entries.');
    }

    final slideNames = entries.keys.toList()
      ..sort((a, b) {
        final numA = int.tryParse(slidePattern.firstMatch(a)?.group(1) ?? '0') ?? 0;
        final numB = int.tryParse(slidePattern.firstMatch(b)?.group(1) ?? '0') ?? 0;
        return numA.compareTo(numB);
      });

    final totalSlides = slideNames.length;
    final batch = <ExtractedPageSegment>[];

    for (int i = 0; i < totalSlides; i++) {
      final name = slideNames[i];
      final slideNum = int.tryParse(slidePattern.firstMatch(name)?.group(1) ?? '${i + 1}') ?? (i + 1);
      final xmlStr = utf8.decode(entries[name]!, allowMalformed: true);
      final textRuns = _extractTagTexts(xmlStr, 'a:t');
      final tables = _extractOoxmlTables(xmlStr, cellTag: 'a:t');
      final slideText = textRuns.join('\n').trim();
      final signals = _analyzeTextSignals(slideText);
      final heading = textRuns.isNotEmpty ? textRuns.first.trim() : signals.heading;

      batch.add(
        ExtractedPageSegment(
          pageNumber: slideNum,
          heading: heading,
          text: slideText,
          tables: tables,
          formulas: signals.formulas,
        ),
      );

      if (batch.length >= batchSize || i == totalSlides - 1) {
        await onBatch(List<ExtractedPageSegment>.from(batch), i + 1, totalSlides);
        batch.clear();
      }
    }

    return ExtractionSummary(totalPages: totalSlides);
  }

  Future<ExtractionSummary> _extractImage(
    String filePath, {
    required BatchSegmentsCallback onBatch,
  }) async {
    final ocr = await ocrEngine.recognizeImage(filePath, pageNumber: 1);
    final warnings = <String>[if (ocr.warning != null) ocr.warning!];
    final text = ocr.text.trim().isNotEmpty
        ? ocr.text.trim()
        : 'Image note (${p.basename(filePath)}): OCR pending or unavailable.';
    final signals = _analyzeTextSignals(text);

    await onBatch(
      [
        ExtractedPageSegment(
          pageNumber: 1,
          heading: signals.heading ?? p.basenameWithoutExtension(filePath),
          text: text,
          formulas: signals.formulas,
          usedOcr: ocr.performed,
        ),
      ],
      1,
      1,
    );

    return ExtractionSummary(
      totalPages: 1,
      warnings: warnings,
      usedOcr: ocr.performed,
    );
  }

  static ({String? heading, List<String> tables, List<String> formulas}) _analyzeTextSignals(
    String text,
  ) {
    final lines = text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    String? heading;
    final tables = <String>[];
    final formulas = <String>[];

    for (final line in lines) {
      if (heading == null) {
        if (line.startsWith('#')) {
          heading = line.replaceFirst(RegExp(r'^#+\s*'), '').trim();
        } else if (line.length >= 4 &&
            line.length <= 72 &&
            !line.endsWith('.') &&
            !line.contains('  ')) {
          heading = line;
        }
      }

      if (line.contains('|') && line.split('|').length >= 3) {
        tables.add(line);
      }

      if (RegExp(r'[=∑∫√±≤≥≈]|->|\^[0-9a-zA-Z({]').hasMatch(line) &&
          line.length <= 160 &&
          line.split(' ').length <= 18) {
        formulas.add(line);
      }
    }

    return (
      heading: heading,
      tables: tables.take(15).toList(),
      formulas: formulas.take(15).toList(),
    );
  }

  static List<({String text, bool isHeading, bool isPageBreak})> _extractDocxParagraphs(
    String xmlStr,
  ) {
    final out = <({String text, bool isHeading, bool isPageBreak})>[];
    final pRegex = RegExp(r'<w:p\b[^>]*>(.*?)</w:p>', dotAll: true);
    final styleRegex = RegExp(r'w:val="Heading\d+"', caseSensitive: false);
    final pageBreakRegex = RegExp(r'<w:br\b[^>]*w:type="page"');

    for (final match in pRegex.allMatches(xmlStr)) {
      final body = match.group(1) ?? '';
      final isHeading = styleRegex.hasMatch(body);
      final isPageBreak = pageBreakRegex.hasMatch(body);
      final runs = _extractTagTexts(body, 'w:t');
      final text = runs.join('').trim();
      if (text.isNotEmpty || isPageBreak) {
        out.add((text: text, isHeading: isHeading, isPageBreak: isPageBreak));
      }
    }
    return out;
  }

  static List<String> _extractTagTexts(String xmlStr, String tagName) {
    final regex = RegExp('<$tagName(?:\\s[^>]*)?>(.*?)</$tagName>', dotAll: true);
    return regex
        .allMatches(xmlStr)
        .map((m) => _decodeXmlEntities(m.group(1) ?? ''))
        .where((s) => s.trim().isNotEmpty)
        .toList();
  }

  static List<String> _extractOoxmlTables(String xmlStr, {required String cellTag}) {
    final tableRows = <String>[];
    final rowTag = cellTag == 'w:t' ? 'w:tr' : 'a:tr';
    final cellContainerTag = cellTag == 'w:t' ? 'w:tc' : 'a:tc';

    final rowRegex = RegExp('<$rowTag\\b[^>]*>(.*?)</$rowTag>', dotAll: true);
    final cellRegex = RegExp('<$cellContainerTag\\b[^>]*>(.*?)</$cellContainerTag>', dotAll: true);

    for (final rowMatch in rowRegex.allMatches(xmlStr)) {
      final rowXml = rowMatch.group(1) ?? '';
      final cells = <String>[];
      for (final cellMatch in cellRegex.allMatches(rowXml)) {
        final texts = _extractTagTexts(cellMatch.group(1) ?? '', cellTag);
        cells.add(texts.join(' ').trim());
      }
      if (cells.any((c) => c.isNotEmpty)) {
        tableRows.add(cells.join(' | '));
      }
    }
    return tableRows.take(25).toList();
  }

  static String _decodeXmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'");
  }
}

/// Pure-Dart ZIP central-directory reader supporting Stored (0) and Deflate (8)
/// entries so DOCX and PPTX files extract reliably without external plugin overhead.
class _ZipCentralDirectoryReader {
  static Future<Map<String, Uint8List>> readEntries(
    String filePath, {
    required bool Function(String name) filter,
  }) async {
    final bytes = await File(filePath).readAsBytes();
    final data = ByteData.sublistView(bytes);

    // Find End of Central Directory (0x06054b50) near tail.
    final minStart = bytes.length > 65557 ? bytes.length - 65557 : 0;
    int eocdOffset = -1;
    for (int i = bytes.length - 22; i >= minStart; i--) {
      if (data.getUint32(i, Endian.little) == 0x06054b50) {
        eocdOffset = i;
        break;
      }
    }
    if (eocdOffset < 0) {
      throw const FormatException('Invalid OOXML ZIP container: missing central directory.');
    }

    final cdSize = data.getUint32(eocdOffset + 12, Endian.little);
    final cdOffset = data.getUint32(eocdOffset + 16, Endian.little);
    final out = <String, Uint8List>{};

    int cursor = cdOffset;
    final cdEnd = (cdOffset + cdSize).clamp(0, bytes.length);

    while (cursor + 46 <= cdEnd) {
      if (data.getUint32(cursor, Endian.little) != 0x02014b50) break;

      final method = data.getUint16(cursor + 10, Endian.little);
      final compressedSize = data.getUint32(cursor + 20, Endian.little);
      final nameLen = data.getUint16(cursor + 28, Endian.little);
      final extraLen = data.getUint16(cursor + 30, Endian.little);
      final commentLen = data.getUint16(cursor + 32, Endian.little);
      final localHeaderOffset = data.getUint32(cursor + 42, Endian.little);

      final nameStart = cursor + 46;
      final nameEnd = nameStart + nameLen;
      if (nameEnd > bytes.length) break;
      final entryName = utf8.decode(bytes.sublist(nameStart, nameEnd), allowMalformed: true);

      cursor = nameEnd + extraLen + commentLen;

      if (!filter(entryName)) continue;
      if (localHeaderOffset + 30 > bytes.length) continue;
      if (data.getUint32(localHeaderOffset, Endian.little) != 0x04034b50) continue;

      final lfhNameLen = data.getUint16(localHeaderOffset + 26, Endian.little);
      final lfhExtraLen = data.getUint16(localHeaderOffset + 28, Endian.little);
      final dataStart = localHeaderOffset + 30 + lfhNameLen + lfhExtraLen;
      final dataEnd = dataStart + compressedSize;
      if (dataEnd > bytes.length) continue;

      final compressedSlice = bytes.sublist(dataStart, dataEnd);
      if (method == 0) {
        out[entryName] = compressedSlice;
      } else if (method == 8) {
        out[entryName] = Uint8List.fromList(ZLibDecoder(raw: true).convert(compressedSlice));
      }
    }

    return out;
  }
}
