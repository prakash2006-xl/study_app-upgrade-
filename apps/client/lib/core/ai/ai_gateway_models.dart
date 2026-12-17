import '../rag/rag_models.dart';

enum HybridAiMode {
  offlineFirst,
  balanced,
  advanced,
}

enum AiTaskType {
  qa,
  summarize,
  explain,
  examAnswer,
  quiz,
  flashcards,
  mathReasoning,
  research,
}

enum TaskComplexity {
  low,
  medium,
  high,
}

class CancellationToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
  }
}

class ModelCapabilities {
  final String providerId;
  final String modelId;
  final bool isLocal;
  final int maxContextTokens;
  final bool supportsStreaming;
  final bool supportsOffline;
  final int estimatedRamMb;

  const ModelCapabilities({
    required this.providerId,
    required this.modelId,
    required this.isLocal,
    required this.maxContextTokens,
    this.supportsStreaming = false,
    this.supportsOffline = false,
    this.estimatedRamMb = 0,
  });
}

class StudyRequest {
  final String requestId;
  final String query;
  final AiTaskType taskType;
  final TaskComplexity complexity;
  final HybridAiMode aiMode;
  final RagAnswerMode ragMode;
  final String? documentId;
  final String? topicId;
  final String promptEnvelope;
  final BoundedRagContext? context;
  final int maxOutputTokens;
  final bool cloudConsentGranted;
  final CancellationToken? cancellationToken;

  const StudyRequest({
    required this.requestId,
    required this.query,
    this.taskType = AiTaskType.qa,
    this.complexity = TaskComplexity.low,
    this.aiMode = HybridAiMode.offlineFirst,
    this.ragMode = RagAnswerMode.myMaterials,
    this.documentId,
    this.topicId,
    required this.promptEnvelope,
    this.context,
    this.maxOutputTokens = 512,
    this.cloudConsentGranted = false,
    this.cancellationToken,
  });
}

class AIResponse {
  final String requestId;
  final String providerId;
  final String modelId;
  final String text;
  final bool usedCloud;
  final bool isFallback;
  final bool escalationOffered;
  final bool requiresCloudConsent;
  final int promptTokens;
  final int completionTokens;
  final int latencyMs;
  final List<VerifiedCitation> verifiedCitations;
  final List<String> warnings;
  final String? error;

  const AIResponse({
    required this.requestId,
    required this.providerId,
    required this.modelId,
    required this.text,
    this.usedCloud = false,
    this.isFallback = false,
    this.escalationOffered = false,
    this.requiresCloudConsent = false,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.latencyMs = 0,
    this.verifiedCitations = const [],
    this.warnings = const [],
    this.error,
  });

  bool get isSuccess => error == null && text.trim().isNotEmpty;
}

class DeviceResourceSnapshot {
  final int availableRamMb;
  final bool isOnline;

  const DeviceResourceSnapshot({
    this.availableRamMb = 2048,
    this.isOnline = false,
  });
}

enum RouteTarget {
  local,
  cloud,
}

class RoutingDecision {
  final RouteTarget target;
  final bool requiresCloudConsent;
  final bool escalationOffered;
  final String reason;

  const RoutingDecision({
    required this.target,
    this.requiresCloudConsent = false,
    this.escalationOffered = false,
    required this.reason,
  });
}

class AiGatewayConfig {
  final HybridAiMode mode;
  final bool cloudConsentGranted;
  final int dailyCloudTokenBudget;
  final int dailyCloudRequestBudget;
  final Duration cloudTimeout;
  final int maxCloudRetries;
  final String? customCloudEndpoint;

  const AiGatewayConfig({
    this.mode = HybridAiMode.offlineFirst,
    this.cloudConsentGranted = false,
    this.dailyCloudTokenBudget = 50000,
    this.dailyCloudRequestBudget = 100,
    this.cloudTimeout = const Duration(seconds: 12),
    this.maxCloudRetries = 1,
    this.customCloudEndpoint,
  });

  AiGatewayConfig copyWith({
    HybridAiMode? mode,
    bool? cloudConsentGranted,
    int? dailyCloudTokenBudget,
    int? dailyCloudRequestBudget,
    Duration? cloudTimeout,
    int? maxCloudRetries,
    String? customCloudEndpoint,
  }) {
    return AiGatewayConfig(
      mode: mode ?? this.mode,
      cloudConsentGranted: cloudConsentGranted ?? this.cloudConsentGranted,
      dailyCloudTokenBudget: dailyCloudTokenBudget ?? this.dailyCloudTokenBudget,
      dailyCloudRequestBudget: dailyCloudRequestBudget ?? this.dailyCloudRequestBudget,
      cloudTimeout: cloudTimeout ?? this.cloudTimeout,
      maxCloudRetries: maxCloudRetries ?? this.maxCloudRetries,
      customCloudEndpoint: customCloudEndpoint ?? this.customCloudEndpoint,
    );
  }
}

class AiUsageSummary {
  final int todayCloudRequests;
  final int todayCloudTokens;
  final int todayLocalRequests;
  final int totalRecordedRequests;

  const AiUsageSummary({
    required this.todayCloudRequests,
    required this.todayCloudTokens,
    required this.todayLocalRequests,
    required this.totalRecordedRequests,
  });
}
