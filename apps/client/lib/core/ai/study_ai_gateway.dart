import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/database_provider.dart';
import '../metadata/metadata_repository.dart';
import '../rag/local_rag_engine.dart';
import '../rag/prompt_injection_guard.dart';
import '../rag/rag_models.dart';
import 'ai_gateway_models.dart';
import 'model_router.dart';
import 'study_ai_provider.dart';
import 'usage_manager.dart';

typedef ConnectivityProbe = Future<DeviceResourceSnapshot> Function();

/// Single unified AI Orchestrator coordinating retrieval context, routing policy,
/// consent enforcement, local/cloud provider execution, fallback recovery, citation
/// verification, and `ai_usage` telemetry.
class StudyAiGateway {
  final LocalRagEngine ragEngine;
  final LocalModelProvider localProvider;
  final StudyAIProvider cloudProvider;
  final UsageManager usageManager;
  final ModelRouter router;
  final ConnectivityProbe resourceProbe;
  final Uuid _uuid = const Uuid();

  StudyAiGateway({
    required this.ragEngine,
    required this.localProvider,
    required this.cloudProvider,
    required this.usageManager,
    this.router = const ModelRouter(),
    ConnectivityProbe? resourceProbe,
  }) : resourceProbe = resourceProbe ??
            (() async => DeviceResourceSnapshot(
                  availableRamMb: 2048,
                  isOnline: await cloudProvider.isAvailable(),
                ));

  Future<AIResponse> executeStudyRequest({
    required String query,
    required AiGatewayConfig config,
    AiTaskType taskType = AiTaskType.qa,
    TaskComplexity complexity = TaskComplexity.low,
    RagAnswerMode ragMode = RagAnswerMode.myMaterials,
    String? documentId,
    String? topicId,
    bool overrideCloudConsentOnce = false,
    CancellationToken? cancellationToken,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return AIResponse(
        requestId: _uuid.v4(),
        providerId: localProvider.providerId,
        modelId: 'validation-guard',
        text: 'Please enter a study question first.',
        error: 'Empty request.',
      );
    }

    final requestId = _uuid.v4();
    final consentGranted = overrideCloudConsentOnce || config.cloudConsentGranted;

    // 1. Obtain minimum authorized local RAG context first (always obeys document_permissions).
    final BoundedRagContext localContext = await ragEngine.retrieveContext(
      query: trimmed,
      documentId: documentId,
      topicId: topicId,
      forCloudAi: false,
    );

    // For potential cloud transmission, filter strictly to cloud-permitted docs ONLY!
    final BoundedRagContext cloudSafeContext = await ragEngine.retrieveContext(
      query: trimmed,
      documentId: documentId,
      topicId: topicId,
      forCloudAi: true,
    );

    final envelopePassages = (config.mode == HybridAiMode.offlineFirst
            ? localContext.passages
            : cloudSafeContext.passages)
        .map(
          (p) => (
            citationTag: '[${p.documentTitle}, p.${p.pageNumber}]',
            content: p.sanitizedContent,
          ),
        )
        .toList();

    final promptEnvelope = PromptInjectionGuard.buildUntrustedContextEnvelope(
      query: trimmed,
      passages: envelopePassages,
    );

    final request = StudyRequest(
      requestId: requestId,
      query: trimmed,
      taskType: taskType,
      complexity: complexity,
      aiMode: config.mode,
      ragMode: ragMode,
      documentId: documentId,
      topicId: topicId,
      promptEnvelope: promptEnvelope,
      context: localContext,
      cloudConsentGranted: consentGranted,
      cancellationToken: cancellationToken,
    );

    // 2. Gather routing inputs
    final resources = await resourceProbe();
    final localCaps = await localProvider.capabilities();
    final cloudReady = resources.isOnline ? await cloudProvider.isAvailable() : false;
    final budgetOk = await usageManager.hasCloudBudgetRemaining(config);

    final decision = router.decide(
      request: request,
      config: config,
      resources: resources,
      localCapabilities: localCaps,
      cloudAvailable: cloudReady,
      cloudBudgetRemaining: budgetOk,
    );

    final warnings = <String>[];
    if (localContext.injectionWarningsPresent) {
      warnings.add('Neutralized untrusted directive text inside retrieved passages.');
    }

    // 3. Execute selected route (with automatic local fallback on cloud failure)
    AIResponse finalResponse;
    if (decision.target == RouteTarget.cloud && !decision.requiresCloudConsent) {
      final cloudEnvelope = PromptInjectionGuard.buildUntrustedContextEnvelope(
        query: trimmed,
        passages: cloudSafeContext.passages
            .map(
              (p) => (
                citationTag: '[${p.documentTitle}, p.${p.pageNumber}]',
                content: p.sanitizedContent,
              ),
            )
            .toList(),
      );

      final cloudReq = StudyRequest(
        requestId: requestId,
        query: trimmed,
        taskType: taskType,
        complexity: complexity,
        aiMode: config.mode,
        ragMode: ragMode,
        documentId: documentId,
        topicId: topicId,
        promptEnvelope: cloudEnvelope,
        context: cloudSafeContext,
        cloudConsentGranted: consentGranted,
        cancellationToken: cancellationToken,
      );

      final cloudResp = await cloudProvider.generate(cloudReq);
      if (cloudResp.isSuccess) {
        final verified = ragEngine.verifyCitations(
          cloudResp.text,
          cloudSafeContext.passages,
        );
        if (verified.rejectedCitationTags.isNotEmpty) {
          warnings.add(
            'Stripped ${verified.rejectedCitationTags.length} unverified cloud citation(s).',
          );
        }
        finalResponse = AIResponse(
          requestId: cloudResp.requestId,
          providerId: cloudResp.providerId,
          modelId: cloudResp.modelId,
          text: verified.validatedText,
          usedCloud: true,
          promptTokens: cloudResp.promptTokens,
          completionTokens: cloudResp.completionTokens,
          latencyMs: cloudResp.latencyMs,
          verifiedCitations: verified.verifiedCitations,
          warnings: [...cloudResp.warnings, ...warnings],
        );
      } else {
        // Cloud provider failure -> non-crashing local fallback
        warnings.add(
          'Cloud provider unavailable (${cloudResp.error}); switched to local fallback.',
        );
        final localFallback = await localProvider.generate(request);
        finalResponse = AIResponse(
          requestId: localFallback.requestId,
          providerId: localFallback.providerId,
          modelId: localFallback.modelId,
          text: localFallback.text,
          usedCloud: false,
          isFallback: true,
          escalationOffered: false,
          promptTokens: localFallback.promptTokens,
          completionTokens: localFallback.completionTokens,
          latencyMs: localFallback.latencyMs,
          verifiedCitations: localFallback.verifiedCitations,
          warnings: [...localFallback.warnings, ...warnings],
        );
      }
    } else {
      final localResp = await localProvider.generate(request);
      if (decision.requiresCloudConsent) {
        warnings.add(decision.reason);
      }
      finalResponse = AIResponse(
        requestId: localResp.requestId,
        providerId: localResp.providerId,
        modelId: localResp.modelId,
        text: localResp.text,
        usedCloud: false,
        isFallback: false,
        escalationOffered: decision.escalationOffered,
        requiresCloudConsent: decision.requiresCloudConsent,
        promptTokens: localResp.promptTokens,
        completionTokens: localResp.completionTokens,
        latencyMs: localResp.latencyMs,
        verifiedCitations: localResp.verifiedCitations,
        warnings: [...localResp.warnings, ...warnings],
      );
    }

    // 4. Record telemetry safely into SQLite ai_usage
    await usageManager.recordUsage(
      provider: finalResponse.providerId,
      modelId: finalResponse.modelId,
      mode: config.mode.name,
      promptTokens: finalResponse.promptTokens,
      completionTokens: finalResponse.completionTokens,
      latencyMs: finalResponse.latencyMs,
    );

    return finalResponse;
  }

  /// Convenience builder for a SQLite-backed default gateway.
  factory StudyAiGateway.fromDatabase({
    required Database db,
    required MetadataRepository metaRepo,
    StudyAIProvider? cloudProviderOverride,
    ConnectivityProbe? resourceProbe,
  }) {
    final rag = LocalRagEngine(db: db, metadataRepository: metaRepo);
    final local = LocalModelProvider(db: db, ragEngine: rag);
    final cloud = cloudProviderOverride ?? CloudModelProvider();
    final usage = UsageManager(db);
    return StudyAiGateway(
      ragEngine: rag,
      localProvider: local,
      cloudProvider: cloud,
      usageManager: usage,
      resourceProbe: resourceProbe,
    );
  }
}

final aiGatewayConfigProvider = StateProvider<AiGatewayConfig>(
  (ref) => const AiGatewayConfig(),
);

final studyAiGatewayProvider = FutureProvider<StudyAiGateway>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  final metaRepo = await ref.watch(metadataRepositoryProvider.future);
  final config = ref.watch(aiGatewayConfigProvider);
  final endpoint = config.customCloudEndpoint;
  return StudyAiGateway.fromDatabase(
    db: db,
    metaRepo: metaRepo,
    cloudProviderOverride: endpoint != null && endpoint.trim().isNotEmpty
        ? CloudModelProvider(
            endpointUrl: endpoint.trim(),
            timeout: config.cloudTimeout,
            maxRetries: config.maxCloudRetries,
          )
        : CloudModelProvider(
            timeout: config.cloudTimeout,
            maxRetries: config.maxCloudRetries,
          ),
  );
});

final aiUsageSummaryProvider = FutureProvider<AiUsageSummary>((ref) async {
  final gateway = await ref.watch(studyAiGatewayProvider.future);
  return gateway.usageManager.getUsageSummary();
});
