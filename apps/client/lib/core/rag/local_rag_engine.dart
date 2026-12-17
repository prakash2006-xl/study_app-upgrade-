import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../database/database_provider.dart';
import '../metadata/metadata_repository.dart';
import 'hybrid_retriever.dart';
import 'prompt_injection_guard.dart';
import 'rag_models.dart';

typedef RagTextGenerator = Future<String> Function({
  required String query,
  required RagAnswerMode mode,
  required String promptEnvelope,
  required BoundedRagContext context,
});

/// Complete offline-capable Local RAG Engine supporting My Materials, Learn More,
/// and Research modes, verified page-level citations, and prompt-injection protection.
class LocalRagEngine {
  final HybridRetriever retriever;
  final MetadataRepository metadataRepository;

  LocalRagEngine({
    required Database db,
    required this.metadataRepository,
  }) : retriever = HybridRetriever(db: db, metaRepo: metadataRepository);

  Future<BoundedRagContext> retrieveContext({
    required String query,
    String? documentId,
    String? topicId,
    List<double>? optionalQueryEmbedding,
    String? embeddingModelId,
    bool forCloudAi = false,
    int maxContextTokens = 1200,
  }) async {
    final analysis = await retriever.analyzeQuestion(
      query,
      scopedDocumentId: documentId,
    );
    return retriever.retrieveHybrid(
      analysis: analysis,
      explicitTopicId: topicId,
      optionalQueryEmbedding: optionalQueryEmbedding,
      embeddingModelId: embeddingModelId,
      forCloudAi: forCloudAi,
      maxContextTokens: maxContextTokens,
    );
  }

  /// Validates every `[DocumentTitle, p.N]` citation inside [responseText] against the
  /// retrieved passages so fabricated or off-page citations are rejected honestly.
  CitationValidationReport verifyCitations(
    String responseText,
    List<RetrievedPassage> allowedPassages,
  ) {
    final allowedKeys = <String, RetrievedPassage>{};
    for (final p in allowedPassages) {
      allowedKeys['${p.documentTitle.toLowerCase()}::${p.pageNumber}'] = p;
    }

    final citationRegex = RegExp(r'\[([^\[\]]+?),\s*p\.(\d+)\]');
    final verified = <VerifiedCitation>[];
    final seenVerifiedKeys = <String>{};
    final rejected = <String>[];

    final cleaned = responseText.replaceAllMapped(citationRegex, (match) {
      final rawTitle = match.group(1)?.trim() ?? '';
      final page = int.tryParse(match.group(2) ?? '');
      final key = '${rawTitle.toLowerCase()}::$page';
      final matchedPassage = allowedKeys[key];

      if (matchedPassage == null) {
        rejected.add(match.group(0)!);
        return '[Unverified citation removed]';
      }

      if (seenVerifiedKeys.add(key)) {
        verified.add(
          VerifiedCitation(
            documentId: matchedPassage.documentId,
            documentTitle: matchedPassage.documentTitle,
            pageNumber: matchedPassage.pageNumber,
            heading: matchedPassage.heading,
            excerpt: _makeExcerpt(matchedPassage.sanitizedContent),
            verified: true,
          ),
        );
      }
      return '[${matchedPassage.documentTitle}, p.${matchedPassage.pageNumber}]';
    });

    return CitationValidationReport(
      validatedText: cleaned,
      verifiedCitations: verified,
      rejectedCitationTags: rejected,
    );
  }

  Future<RagAnswerResult> answerQuestion({
    required String query,
    RagAnswerMode mode = RagAnswerMode.myMaterials,
    String? documentId,
    String? topicId,
    List<double>? optionalQueryEmbedding,
    String? embeddingModelId,
    bool forCloudAi = false,
    bool allowExternalResearch = false,
    RagTextGenerator? generator,
    int maxContextTokens = 1200,
  }) async {
    final analysis = await retriever.analyzeQuestion(
      query,
      scopedDocumentId: documentId,
    );
    final context = await retriever.retrieveHybrid(
      analysis: analysis,
      explicitTopicId: topicId,
      optionalQueryEmbedding: optionalQueryEmbedding,
      embeddingModelId: embeddingModelId,
      forCloudAi: forCloudAi,
      maxContextTokens: maxContextTokens,
    );

    final warnings = <String>[];
    if (context.injectionWarningsPresent) {
      warnings.add(
        'Untrusted directive-like text inside retrieved document material was neutralized automatically.',
      );
    }
    if (context.lowExtractionQualityDocs.isNotEmpty) {
      warnings.add(
        'Some documents had sparse or incomplete text extraction: ${context.lowExtractionQualityDocs.join(', ')}.',
      );
    }

    final promptEnvelope = PromptInjectionGuard.buildUntrustedContextEnvelope(
      query: query,
      passages: context.passages
          .map(
            (p) => (
              citationTag: '[${p.documentTitle}, p.${p.pageNumber}]',
              content: p.sanitizedContent,
            ),
          )
          .toList(),
    );

    // Build primary grounded materials section
    String primarySection;
    final citations = <VerifiedCitation>[];
    final rejectedCitations = <String>[];
    final bool supported = context.isSufficient;

    if (!supported) {
      primarySection = _buildUnsupportedMaterialsMessage(
        query: query,
        lowQualityDocs: context.lowExtractionQualityDocs,
        forCloudAi: forCloudAi,
      );
    } else if (generator != null && mode == RagAnswerMode.myMaterials) {
      final rawGenerated = await generator(
        query: query,
        mode: mode,
        promptEnvelope: promptEnvelope,
        context: context,
      );
      final report = verifyCitations(rawGenerated, context.passages);
      primarySection = report.validatedText;
      citations.addAll(report.verifiedCitations);
      rejectedCitations.addAll(report.rejectedCitationTags);
      if (citations.isEmpty) {
        // Attach verified source references from the retrieved passages used.
        citations.addAll(_citationsFromPassages(context.passages));
      }
      if (rejectedCitations.isNotEmpty) {
        warnings.add(
          'Removed ${rejectedCitations.length} unverified citation(s) not present in indexed source pages.',
        );
      }
    } else {
      primarySection = _buildDeterministicMaterialSynthesis(
        analysis: analysis,
        passages: context.passages,
      );
      citations.addAll(_citationsFromPassages(context.passages));
    }

    // Build separated supplementary or external research sections per mode
    String? supplementarySection;
    String? externalResearchSection;

    if (mode == RagAnswerMode.learnMore) {
      supplementarySection = await _buildSupplementarySection(
        analysis: analysis,
        context: context,
        promptEnvelope: promptEnvelope,
        generator: generator,
      );
    } else if (mode == RagAnswerMode.research) {
      if (!allowExternalResearch) {
        externalResearchSection =
            'External research sources were not accessed because external research permission is turned off. Showing only your imported study materials.';
      } else if (generator == null) {
        externalResearchSection =
            'No external research provider is currently connected/online. Showing only verified local study materials.';
      } else {
        try {
          final rawExt = await generator(
            query: query,
            mode: mode,
            promptEnvelope: promptEnvelope,
            context: context,
          );
          externalResearchSection = rawExt.trim();
        } catch (e) {
          externalResearchSection =
              'External research provider unavailable ($e). Local study materials remain available above.';
          warnings.add('External research request failed safely; fell back to local materials.');
        }
      }
    }

    final formatted = _formatModeOutput(
      mode: mode,
      primaryMaterialSection: primarySection,
      supplementarySection: supplementarySection,
      externalResearchSection: externalResearchSection,
      citations: citations,
      warnings: warnings,
    );

    return RagAnswerResult(
      mode: mode,
      query: query,
      analysis: analysis,
      primaryMaterialSection: primarySection,
      supplementarySection: supplementarySection,
      externalResearchSection: externalResearchSection,
      formattedAnswer: formatted,
      citations: citations,
      rejectedCitations: rejectedCitations,
      isSupportedInMaterials: supported,
      warnings: warnings,
    );
  }

  String _buildUnsupportedMaterialsMessage({
    required String query,
    required List<String> lowQualityDocs,
    required bool forCloudAi,
  }) {
    final buffer = StringBuffer()
      ..write('Your ${forCloudAi ? "cloud-permitted " : ""}imported study materials do not contain verified passages supporting "$query".');
    if (lowQualityDocs.isNotEmpty) {
      buffer.write(
        '\nNote: Extraction quality was incomplete for ${lowQualityDocs.join(', ')}, which may omit scanned pages.',
      );
    }
    return buffer.toString();
  }

  String _buildDeterministicMaterialSynthesis({
    required QuestionAnalysis analysis,
    required List<RetrievedPassage> passages,
  }) {
    final buffer = StringBuffer();
    if (analysis.intent == QueryIntent.comparison && passages.length > 1) {
      final grouped = <String, List<RetrievedPassage>>{};
      for (final p in passages) {
        grouped.putIfAbsent(p.documentTitle, () => []).add(p);
      }
      buffer.writeln('Comparison across ${grouped.length} imported document(s):');
      for (final entry in grouped.entries) {
        buffer.writeln();
        buffer.writeln('- ${entry.key}:');
        for (final p in entry.value) {
          final headingLabel = p.heading != null ? '${p.heading}: ' : '';
          buffer.writeln(
            '  • $headingLabel${_makeExcerpt(p.sanitizedContent, maxLen: 260)} [${p.documentTitle}, p.${p.pageNumber}]',
          );
        }
      }
      return buffer.toString().trim();
    }

    for (final p in passages) {
      final headingLabel = p.heading != null && p.heading!.isNotEmpty ? '${p.heading} — ' : '';
      buffer.writeln(
        '• $headingLabel${_makeExcerpt(p.sanitizedContent, maxLen: 320)} [${p.documentTitle}, p.${p.pageNumber}]',
      );
    }
    return buffer.toString().trim();
  }

  Future<String> _buildSupplementarySection({
    required QuestionAnalysis analysis,
    required BoundedRagContext context,
    required String promptEnvelope,
    RagTextGenerator? generator,
  }) async {
    if (generator != null) {
      try {
        final raw = await generator(
          query: analysis.originalQuery,
          mode: RagAnswerMode.learnMore,
          promptEnvelope: promptEnvelope,
          context: context,
        );
        return raw.trim();
      } catch (_) {}
    }

    final relatedNotes = <String>[];
    for (final topicId in analysis.detectedTopicIds.take(2)) {
      final edges = await metadataRepository.getRelationshipsForTopic(topicId);
      for (final edge in edges.take(3)) {
        relatedNotes.add(
          'Connected concept relation: ${edge.relationshipType.replaceAll('_', ' ')} (weight ${edge.weight.toStringAsFixed(1)})',
        );
      }
    }

    if (relatedNotes.isEmpty) {
      return 'Supplementary guidance (not from uploaded files): Break the retrieved passages above into definitions, key formulas, and one practice example to verify understanding.';
    }
    return 'Supplementary guidance (not from uploaded files):\n${relatedNotes.map((n) => '• $n').join('\n')}';
  }

  String _formatModeOutput({
    required RagAnswerMode mode,
    required String primaryMaterialSection,
    String? supplementarySection,
    String? externalResearchSection,
    required List<VerifiedCitation> citations,
    required List<String> warnings,
  }) {
    final buffer = StringBuffer();
    if (mode == RagAnswerMode.myMaterials) {
      buffer.writeln('From Your Materials (Grounded Only):');
      buffer.writeln(primaryMaterialSection);
    } else if (mode == RagAnswerMode.learnMore) {
      buffer.writeln('From Your Materials:');
      buffer.writeln(primaryMaterialSection);
      if (supplementarySection != null && supplementarySection.isNotEmpty) {
        buffer.writeln();
        buffer.writeln('Supplementary Explanation (Separate from Uploaded Materials):');
        buffer.writeln(supplementarySection);
      }
    } else {
      buffer.writeln('From Your Materials:');
      buffer.writeln(primaryMaterialSection);
      if (externalResearchSection != null && externalResearchSection.isNotEmpty) {
        buffer.writeln();
        buffer.writeln('External Research (Separate Attribution):');
        buffer.writeln(externalResearchSection);
      }
    }

    if (citations.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('Verified Sources: ${citations.map((c) => c.formattedTag).join(' ')}');
    }
    if (warnings.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('Notices: ${warnings.join(' | ')}');
    }
    return buffer.toString().trim();
  }

  List<VerifiedCitation> _citationsFromPassages(List<RetrievedPassage> passages) {
    final seen = <String>{};
    final out = <VerifiedCitation>[];
    for (final p in passages) {
      final key = '${p.documentId}::${p.pageNumber}';
      if (seen.add(key)) {
        out.add(
          VerifiedCitation(
            documentId: p.documentId,
            documentTitle: p.documentTitle,
            pageNumber: p.pageNumber,
            heading: p.heading,
            excerpt: _makeExcerpt(p.sanitizedContent),
            verified: true,
          ),
        );
      }
    }
    return out;
  }

  static String _makeExcerpt(String content, {int maxLen = 180}) {
    final oneLine = content.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (oneLine.length <= maxLen) return oneLine;
    return '${oneLine.substring(0, maxLen).trim()}...';
  }
}

final localRagEngineProvider = FutureProvider<LocalRagEngine>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  final metaRepo = await ref.watch(metadataRepositoryProvider.future);
  return LocalRagEngine(db: db, metadataRepository: metaRepo);
});
