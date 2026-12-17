import 'automation_models.dart';

typedef ApprovalPromptCallback = Future<bool> Function(
  ToolSchema schema,
  Map<String, dynamic> validatedArgs,
);

class PermissionEvaluation {
  final bool permitted;
  final AutomationActionStatus failureStatus;
  final String reason;
  final bool approvalRequired;
  final bool approved;
  final Map<String, dynamic> validatedArgs;

  const PermissionEvaluation({
    required this.permitted,
    required this.failureStatus,
    required this.reason,
    required this.approvalRequired,
    required this.approved,
    this.validatedArgs = const {},
  });
}

/// Enforces strict tool allowlisting, input validation, anti-injection security guards
/// (no shell, raw SQL, arbitrary paths, or unapproved external transfer), and explicit
/// user approval before sensitive operations execute.
class AutomationPermissionManager {
  static const Set<String> _explicitlyBlockedToolNames = {
    'shell',
    'run_shell',
    'exec',
    'bash',
    'process_run',
    'raw_sql',
    'execute_sql',
    'sql_query',
    'arbitrary_file_read',
    'arbitrary_file_write',
    'http_request',
    'fetch_url',
    'system_command',
  };

  static final RegExp _unsafeSqlPattern = RegExp(
    r'(\bDROP\s+TABLE\b|\bTRUNCATE\s+TABLE\b|\bALTER\s+TABLE\b|\bPRAGMA\s+|;\s*DELETE\s+FROM\b|--\s*$)',
    caseSensitive: false,
  );

  static final RegExp _unsafeShellPattern = RegExp(
    r'(\$\(|`[^`]+`|\brm\s+-rf\b|&&\s*\w|\|\|\s*\w|;\s*(curl|wget|bash|sh|chmod|chown)\b)',
    caseSensitive: false,
  );

  static final RegExp _unsafePathPattern = RegExp(
    r'(\.\.|^/|^[a-zA-Z]:[\\/]|^~[/\\]|[\x00-\x1f])',
  );

  Future<PermissionEvaluation> evaluate({
    required String requestedToolName,
    required ToolSchema? schema,
    required Map<String, dynamic> rawArgs,
    required bool cloudConsentGranted,
    ApprovalPromptCallback? approvalCallback,
  }) async {
    final normalizedName = requestedToolName.trim();
    if (_explicitlyBlockedToolNames.contains(normalizedName.toLowerCase()) || schema == null) {
      return PermissionEvaluation(
        permitted: false,
        failureStatus: AutomationActionStatus.blockedForbidden,
        reason: schema == null
            ? 'Tool "$normalizedName" is not registered in ControlledToolRegistry and is blocked.'
            : 'Tool "$normalizedName" is forbidden by security policy.',
        approvalRequired: false,
        approved: false,
      );
    }

    // 1. Validate arguments strictly against ToolSchema
    final allowedKeys = {for (final spec in schema.parameters) spec.name};
    for (final key in rawArgs.keys) {
      if (!allowedKeys.contains(key)) {
        return PermissionEvaluation(
          permitted: false,
          failureStatus: AutomationActionStatus.failedValidation,
          reason: 'Unexpected parameter "$key" for tool "${schema.name}".',
          approvalRequired: schema.riskLevel == ToolRiskLevel.approvalRequired,
          approved: false,
        );
      }
    }

    final validated = <String, dynamic>{};
    for (final spec in schema.parameters) {
      final hasValue = rawArgs.containsKey(spec.name) && rawArgs[spec.name] != null;
      if (!hasValue) {
        if (spec.required) {
          return PermissionEvaluation(
            permitted: false,
            failureStatus: AutomationActionStatus.failedValidation,
            reason: 'Missing required parameter "${spec.name}".',
            approvalRequired: schema.riskLevel == ToolRiskLevel.approvalRequired,
            approved: false,
          );
        }
        continue;
      }

      final val = rawArgs[spec.name];
      switch (spec.type) {
        case ToolParamType.string:
          if (val is! String) {
            return PermissionEvaluation(
              permitted: false,
              failureStatus: AutomationActionStatus.failedValidation,
              reason: 'Parameter "${spec.name}" must be a String.',
              approvalRequired: schema.riskLevel == ToolRiskLevel.approvalRequired,
              approved: false,
            );
          }
          final trimmed = val.trim();
          if (spec.required && trimmed.isEmpty) {
            return PermissionEvaluation(
              permitted: false,
              failureStatus: AutomationActionStatus.failedValidation,
              reason: 'Required parameter "${spec.name}" cannot be empty.',
              approvalRequired: schema.riskLevel == ToolRiskLevel.approvalRequired,
              approved: false,
            );
          }
          if (trimmed.length > spec.maxLength) {
            return PermissionEvaluation(
              permitted: false,
              failureStatus: AutomationActionStatus.failedValidation,
              reason: 'Parameter "${spec.name}" exceeds max length (${spec.maxLength}).',
              approvalRequired: schema.riskLevel == ToolRiskLevel.approvalRequired,
              approved: false,
            );
          }
          if (spec.allowedValues != null && !spec.allowedValues!.contains(trimmed)) {
            return PermissionEvaluation(
              permitted: false,
              failureStatus: AutomationActionStatus.failedValidation,
              reason:
                  'Parameter "${spec.name}" must be one of ${spec.allowedValues!.join(", ")}.',
              approvalRequired: schema.riskLevel == ToolRiskLevel.approvalRequired,
              approved: false,
            );
          }
          if (_unsafeSqlPattern.hasMatch(trimmed) || _unsafeShellPattern.hasMatch(trimmed)) {
            return PermissionEvaluation(
              permitted: false,
              failureStatus: AutomationActionStatus.blockedForbidden,
              reason: 'Blocked unsafe SQL or shell pattern in parameter "${spec.name}".',
              approvalRequired: schema.riskLevel == ToolRiskLevel.approvalRequired,
              approved: false,
            );
          }
          if (spec.name == 'filename' && _unsafePathPattern.hasMatch(trimmed)) {
            return PermissionEvaluation(
              permitted: false,
              failureStatus: AutomationActionStatus.blockedForbidden,
              reason: 'Blocked arbitrary path or traversal in filename "$trimmed".',
              approvalRequired: schema.riskLevel == ToolRiskLevel.approvalRequired,
              approved: false,
            );
          }
          validated[spec.name] = trimmed;
          break;

        case ToolParamType.intValue:
          if (val is! int) {
            return PermissionEvaluation(
              permitted: false,
              failureStatus: AutomationActionStatus.failedValidation,
              reason: 'Parameter "${spec.name}" must be an integer.',
              approvalRequired: schema.riskLevel == ToolRiskLevel.approvalRequired,
              approved: false,
            );
          }
          if ((spec.minValue != null && val < spec.minValue!) ||
              (spec.maxValue != null && val > spec.maxValue!)) {
            return PermissionEvaluation(
              permitted: false,
              failureStatus: AutomationActionStatus.failedValidation,
              reason: 'Parameter "${spec.name}" ($val) is outside allowed range.',
              approvalRequired: schema.riskLevel == ToolRiskLevel.approvalRequired,
              approved: false,
            );
          }
          validated[spec.name] = val;
          break;

        case ToolParamType.boolValue:
          if (val is! bool) {
            return PermissionEvaluation(
              permitted: false,
              failureStatus: AutomationActionStatus.failedValidation,
              reason: 'Parameter "${spec.name}" must be a boolean.',
              approvalRequired: schema.riskLevel == ToolRiskLevel.approvalRequired,
              approved: false,
            );
          }
          validated[spec.name] = val;
          break;
      }
    }

    // 2. Cloud / external transfer consent check when required
    if (schema.requiresCloudConsent && !cloudConsentGranted) {
      return PermissionEvaluation(
        permitted: false,
        failureStatus: AutomationActionStatus.rejected,
        reason:
            'External information transfer requires Cloud Escalation consent in AI Settings in addition to action approval.',
        approvalRequired: true,
        approved: false,
        validatedArgs: validated,
      );
    }

    // 3. Approval gate for non-routine operations
    final needsApproval = schema.riskLevel == ToolRiskLevel.approvalRequired;
    if (!needsApproval) {
      return PermissionEvaluation(
        permitted: true,
        failureStatus: AutomationActionStatus.executedVerified,
        reason: 'Routine tool permitted.',
        approvalRequired: false,
        approved: true,
        validatedArgs: validated,
      );
    }

    if (approvalCallback == null) {
      return PermissionEvaluation(
        permitted: false,
        failureStatus: AutomationActionStatus.pendingApproval,
        reason: 'Explicit user approval is required before executing "${schema.title}".',
        approvalRequired: true,
        approved: false,
        validatedArgs: validated,
      );
    }

    final granted = await approvalCallback(schema, Map.unmodifiable(validated));
    if (!granted) {
      return PermissionEvaluation(
        permitted: false,
        failureStatus: AutomationActionStatus.rejected,
        reason: 'User denied approval for "${schema.title}".',
        approvalRequired: true,
        approved: false,
        validatedArgs: validated,
      );
    }

    return PermissionEvaluation(
      permitted: true,
      failureStatus: AutomationActionStatus.executedVerified,
      reason: 'Explicit user approval granted.',
      approvalRequired: true,
      approved: true,
      validatedArgs: validated,
    );
  }
}
