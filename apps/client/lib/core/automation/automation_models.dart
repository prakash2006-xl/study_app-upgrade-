/// Risk classification for every tool registered in Study Mastery's Controlled AI Automation OS.
enum ToolRiskLevel {
  /// Read-only or safe additive study operations permitted without blocking prompts.
  routine,

  /// Mutating, destructive, or external operations that strictly require explicit user approval.
  approvalRequired,
}

enum ToolParamType {
  string,
  intValue,
  boolValue,
}

enum AutomationActionStatus {
  executedVerified,
  pendingApproval,
  rejected,
  failedValidation,
  failedExecution,
  blockedForbidden,
  failedVerification,
}

class ToolParameterSpec {
  final String name;
  final ToolParamType type;
  final bool required;
  final String description;
  final int maxLength;
  final int? minValue;
  final int? maxValue;
  final List<String>? allowedValues;

  const ToolParameterSpec({
    required this.name,
    required this.type,
    this.required = false,
    required this.description,
    this.maxLength = 300,
    this.minValue,
    this.maxValue,
    this.allowedValues,
  });
}

class ToolSchema {
  final String name;
  final String title;
  final String description;
  final ToolRiskLevel riskLevel;
  final List<ToolParameterSpec> parameters;
  final bool requiresCloudConsent;

  const ToolSchema({
    required this.name,
    required this.title,
    required this.description,
    required this.riskLevel,
    this.parameters = const [],
    this.requiresCloudConsent = false,
  });
}

class AutomationActionRequest {
  final String toolName;
  final Map<String, dynamic> arguments;
  final String actor;

  const AutomationActionRequest({
    required this.toolName,
    this.arguments = const {},
    this.actor = 'ai_agent',
  });
}

class AutomationVerificationResult {
  final bool passed;
  final String summary;
  final int verifiedCount;

  const AutomationVerificationResult({
    required this.passed,
    required this.summary,
    this.verifiedCount = 0,
  });
}

class AutomationActionResult {
  final String logId;
  final String toolName;
  final AutomationActionStatus status;
  final String message;
  final bool approvalRequired;
  final bool approved;
  final AutomationVerificationResult? verification;
  final Map<String, dynamic> data;
  final DateTime executedAt;

  const AutomationActionResult({
    required this.logId,
    required this.toolName,
    required this.status,
    required this.message,
    required this.approvalRequired,
    required this.approved,
    this.verification,
    this.data = const {},
    required this.executedAt,
  });

  bool get isSuccess => status == AutomationActionStatus.executedVerified;
}

class ActionLogEntry {
  final String id;
  final String actor;
  final String toolName;
  final String? argsSummary;
  final bool approvalRequired;
  final bool approved;
  final String status;
  final String? resultSummary;
  final DateTime createdAt;

  const ActionLogEntry({
    required this.id,
    required this.actor,
    required this.toolName,
    this.argsSummary,
    required this.approvalRequired,
    required this.approved,
    required this.status,
    this.resultSummary,
    required this.createdAt,
  });

  factory ActionLogEntry.fromMap(Map<String, dynamic> map) {
    return ActionLogEntry(
      id: map['id'] as String,
      actor: map['actor'] as String,
      toolName: map['tool_name'] as String,
      argsSummary: map['args_summary'] as String?,
      approvalRequired: ((map['approval_required'] as int?) ?? 0) == 1,
      approved: ((map['approved'] as int?) ?? 0) == 1,
      status: map['status'] as String,
      resultSummary: map['result_summary'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'actor': actor,
      'tool_name': toolName,
      'args_summary': argsSummary,
      'approval_required': approvalRequired ? 1 : 0,
      'approved': approved ? 1 : 0,
      'status': status,
      'result_summary': resultSummary,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }
}
