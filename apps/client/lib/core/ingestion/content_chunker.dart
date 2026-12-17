import 'package:uuid/uuid.dart';
import 'ingestion_models.dart';

/// Splits extracted page/slide segments into bounded, page-aware overlapping chunks.
class ContentChunker {
  final int maxChunkChars;
  final int overlapChars;
  final Uuid _uuid = const Uuid();

  const ContentChunker({
    this.maxChunkChars = 900,
    this.overlapChars = 120,
  });

  List<DocumentChunkRecord> chunkSegment({
    required String documentId,
    required ExtractedPageSegment segment,
    required int startingChunkIndex,
    DateTime? timestamp,
  }) {
    final now = timestamp ?? DateTime.now();
    final buffer = StringBuffer(segment.text.trim());

    if (segment.tables.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('[Tables]');
      for (final table in segment.tables) {
        buffer.writeln(table);
      }
    }
    if (segment.formulas.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('[Formulas]');
      for (final formula in segment.formulas) {
        buffer.writeln(formula);
      }
    }

    final normalized = buffer
        .toString()
        .replaceAll(RegExp(r'\r\n?'), '\n')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();

    if (normalized.isEmpty) {
      return const [];
    }

    final chunks = <DocumentChunkRecord>[];
    int cursor = 0;
    int chunkIndex = startingChunkIndex;

    while (cursor < normalized.length) {
      int end = (cursor + maxChunkChars).clamp(0, normalized.length);
      if (end < normalized.length) {
        // Prefer splitting cleanly on a paragraph or sentence boundary.
        final paragraphBreak = normalized.lastIndexOf('\n', end);
        if (paragraphBreak > cursor + (maxChunkChars ~/ 2)) {
          end = paragraphBreak;
        } else {
          final sentenceBreak = normalized.lastIndexOf('. ', end);
          if (sentenceBreak > cursor + (maxChunkChars ~/ 2)) {
            end = sentenceBreak + 1;
          }
        }
      }

      final slice = normalized.substring(cursor, end).trim();
      if (slice.isNotEmpty) {
        chunks.add(
          DocumentChunkRecord(
            id: _uuid.v4(),
            documentId: documentId,
            pageNumber: segment.pageNumber,
            chunkIndex: chunkIndex++,
            heading: segment.heading,
            content: slice,
            tokenEstimate: (slice.length / 4).ceil().clamp(1, 10000),
            createdAt: now,
          ),
        );
      }

      if (end >= normalized.length) break;
      final nextCursor = end - overlapChars;
      cursor = nextCursor > cursor ? nextCursor : end;
    }

    return chunks;
  }
}
