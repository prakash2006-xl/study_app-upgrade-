import 'ai_gateway_models.dart';

/// Determines whether a request should execute locally or escalate to an authorized
/// cloud provider based on AI mode, task complexity, connectivity, RAM, context size,
/// usage budget, and explicit cloud consent.
class ModelRouter {
  const ModelRouter();

  RoutingDecision decide({
    required StudyRequest request,
    required AiGatewayConfig config,
    required DeviceResourceSnapshot resources,
    required ModelCapabilities localCapabilities,
    required bool cloudAvailable,
    required bool cloudBudgetRemaining,
  }) {
    final contextTokens = request.context?.totalTokensEstimated ?? 0;
    final exceedsLocalContext = contextTokens > localCapabilities.maxContextTokens;
    final isComplexTask = request.complexity == TaskComplexity.high ||
        request.taskType == AiTaskType.research ||
        exceedsLocalContext;
    final consentGranted = request.cloudConsentGranted || config.cloudConsentGranted;

    // 1. Offline First mode never silently invokes cloud providers.
    if (config.mode == HybridAiMode.offlineFirst) {
      return RoutingDecision(
        target: RouteTarget.local,
        escalationOffered: isComplexTask && resources.isOnline,
        reason: 'Offline First mode keeps all inference and study retrieval on-device.',
      );
    }

    // 2. Device offline or cloud provider unavailable -> local fallback.
    if (!resources.isOnline || !cloudAvailable) {
      return const RoutingDecision(
        target: RouteTarget.local,
        escalationOffered: false,
        reason: 'Internet or cloud provider is unavailable; using local intelligence.',
      );
    }

    // 3. Usage budget exhausted -> protect user with local fallback.
    if (!cloudBudgetRemaining) {
      return const RoutingDecision(
        target: RouteTarget.local,
        escalationOffered: false,
        reason: 'Daily cloud usage budget reached; falling back to local intelligence.',
      );
    }

    // 4. Balanced mode: routine work stays local; complex work escalates only with consent.
    if (config.mode == HybridAiMode.balanced) {
      if (!isComplexTask && localCapabilities.supportsOffline) {
        return const RoutingDecision(
          target: RouteTarget.local,
          escalationOffered: true,
          reason: 'Balanced mode handles routine tasks locally to minimize data transfer.',
        );
      }
      if (!consentGranted) {
        return const RoutingDecision(
          target: RouteTarget.local,
          requiresCloudConsent: true,
          escalationOffered: true,
          reason: 'Cloud escalation requires explicit user consent before transmitting context.',
        );
      }
      return const RoutingDecision(
        target: RouteTarget.cloud,
        reason: 'Balanced mode escalated complex task to authorized cloud provider.',
      );
    }

    // 5. Advanced mode: prefers cloud for medium/high reasoning when consent is granted.
    if (!consentGranted) {
      return const RoutingDecision(
        target: RouteTarget.local,
        requiresCloudConsent: true,
        escalationOffered: true,
        reason: 'Advanced mode is paused for cloud calls until explicit consent is granted.',
      );
    }

    if (request.complexity == TaskComplexity.low &&
        resources.availableRamMb >= 2048 &&
        localCapabilities.supportsOffline &&
        request.taskType == AiTaskType.qa) {
      return const RoutingDecision(
        target: RouteTarget.local,
        escalationOffered: true,
        reason: 'Fast local grounded Q&A selected for low-complexity query.',
      );
    }

    return const RoutingDecision(
      target: RouteTarget.cloud,
      reason: 'Advanced mode routed request to authorized cloud provider.',
    );
  }
}
