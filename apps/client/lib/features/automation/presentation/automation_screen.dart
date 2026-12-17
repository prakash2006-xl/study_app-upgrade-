import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/automation/automation_action_executor.dart';
import '../../../core/automation/automation_audit_logger.dart';
import '../../../core/automation/automation_models.dart';
import '../../../core/automation/controlled_tool_registry.dart';

/// Displays an explicit approval confirmation dialog before executing any sensitive
/// or destructive automation tool.
Future<bool> showAutomationApprovalDialog(
  BuildContext context,
  ToolSchema schema,
  Map<String, dynamic> validatedArgs,
) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.verified_user_outlined, color: Colors.orangeAccent),
          const SizedBox(width: 8),
          Expanded(child: Text('Approve "${schema.title}"?')),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(schema.description),
          const SizedBox(height: 12),
          const Text(
            'Validated Arguments:',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              validatedArgs.isEmpty
                  ? 'No arguments'
                  : validatedArgs.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
          if (schema.requiresCloudConsent) ...[
            const SizedBox(height: 10),
            const Text(
              'Note: External summary transfer also requires Cloud Escalation consent.',
              style: TextStyle(fontSize: 12, color: Colors.amberAccent),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Deny'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Approve & Execute'),
        ),
      ],
    ),
  );
  return result ?? false;
}

class AutomationScreen extends ConsumerStatefulWidget {
  const AutomationScreen({super.key});

  @override
  ConsumerState<AutomationScreen> createState() => _AutomationScreenState();
}

class _AutomationScreenState extends ConsumerState<AutomationScreen> {
  final TextEditingController _commandController = TextEditingController();
  bool _running = false;
  AutomationActionResult? _lastResult;
  List<ActionLogEntry> _logs = const [];

  @override
  void initState() {
    super.initState();
    _loadLogs();
  }

  @override
  void dispose() {
    _commandController.dispose();
    super.dispose();
  }

  Future<void> _loadLogs() async {
    try {
      final logger = await ref.read(automationAuditLoggerProvider.future);
      final logs = await logger.getRecentLogs(limit: 40);
      if (mounted) {
        setState(() => _logs = logs);
      }
    } catch (_) {}
  }

  Future<void> _runPrompt(String prompt) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) return;

    setState(() => _running = true);
    try {
      final executor = await ref.read(automationActionExecutorProvider.future);
      final req = executor.planner.planPrompt(trimmed);
      final res = await executor.execute(
        req,
        approvalCallback: (schema, args) {
          if (!mounted) return Future.value(false);
          return showAutomationApprovalDialog(context, schema, args);
        },
      );
      if (mounted) {
        setState(() => _lastResult = res);
      }
      await _loadLogs();
    } finally {
      if (mounted) {
        setState(() => _running = false);
      }
    }
  }

  Future<void> _runExplicitRequest(AutomationActionRequest request) async {
    setState(() => _running = true);
    try {
      final executor = await ref.read(automationActionExecutorProvider.future);
      final res = await executor.execute(
        request,
        approvalCallback: (schema, args) {
          if (!mounted) return Future.value(false);
          return showAutomationApprovalDialog(context, schema, args);
        },
      );
      if (mounted) {
        setState(() => _lastResult = res);
      }
      await _loadLogs();
    } finally {
      if (mounted) {
        setState(() => _running = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final registry = ControlledToolRegistry();
    final routine = registry.routineSchemas;
    final approvalRequired = registry.approvalRequiredSchemas;

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Automation & Audit Log'),
        actions: [
          IconButton(
            tooltip: 'Refresh audit logs',
            onPressed: _loadLogs,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Controlled Action Runner',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Every action is schema-validated, permission-checked, verified after execution, and logged. Destructive and external actions require explicit approval.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _commandController,
                          decoration: const InputDecoration(
                            hintText: 'e.g. analyze learning performance, search notes...',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onSubmitted: _runPrompt,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _running ? null : () => _runPrompt(_commandController.text),
                        icon: _running
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.play_arrow_rounded),
                        label: const Text('Run'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        label: const Text('Analyze Performance'),
                        onPressed: _running
                            ? null
                            : () => _runExplicitRequest(
                                  const AutomationActionRequest(
                                    toolName: 'analyze_learning_performance',
                                    arguments: {'includeReadiness': true},
                                  ),
                                ),
                      ),
                      ActionChip(
                        label: const Text('Export Analytics (Approval)'),
                        onPressed: _running
                            ? null
                            : () => _runExplicitRequest(
                                  const AutomationActionRequest(
                                    toolName: 'export_private_data',
                                    arguments: {
                                      'exportType': 'analytics',
                                      'filename': 'analytics_snapshot.json',
                                    },
                                  ),
                                ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_lastResult != null) ...[
            const SizedBox(height: 12),
            Card(
              color: _lastResult!.isSuccess
                  ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.35)
                  : Theme.of(context).colorScheme.errorContainer.withValues(alpha: 0.35),
              child: ListTile(
                leading: Icon(
                  _lastResult!.isSuccess
                      ? Icons.check_circle_outline
                      : Icons.shield_outlined,
                ),
                title: Text('${_lastResult!.toolName} • ${_lastResult!.status.name}'),
                subtitle: Text(
                  '${_lastResult!.message}'
                  '${_lastResult!.verification != null ? "\nVerified: ${_lastResult!.verification!.summary}" : ""}',
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            'Registered Tool Policies',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
          const SizedBox(height: 6),
          Card(
            child: Column(
              children: [
                ...routine.map(
                  (s) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.bolt_rounded, color: Colors.tealAccent, size: 20),
                    title: Text(s.title),
                    subtitle: Text('${s.name} • Routine Permitted', style: const TextStyle(fontSize: 12)),
                  ),
                ),
                const Divider(height: 1),
                ...approvalRequired.map(
                  (s) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.lock_outline_rounded, color: Colors.orangeAccent, size: 20),
                    title: Text(s.title),
                    subtitle: Text('${s.name} • Explicit Approval Required', style: const TextStyle(fontSize: 12)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Recent Action Audit Logs (${_logs.length})',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
          const SizedBox(height: 6),
          if (_logs.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('No automation actions recorded yet.'),
              ),
            )
          else
            ..._logs.map(
              (log) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  dense: true,
                  leading: Icon(
                    log.status == AutomationActionStatus.executedVerified.name
                        ? Icons.verified_rounded
                        : Icons.policy_outlined,
                    size: 20,
                  ),
                  title: Text('${log.toolName} (${log.status})'),
                  subtitle: Text(
                    'Actor: ${log.actor} • Approval: ${log.approvalRequired ? (log.approved ? "Approved" : "Required/Denied") : "Routine"}\n'
                    '${log.resultSummary ?? ""}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
