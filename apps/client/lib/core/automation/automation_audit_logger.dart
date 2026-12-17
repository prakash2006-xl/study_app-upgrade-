import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/database_provider.dart';
import 'automation_models.dart';

/// Persists validated, permission-checked, and blocked automation events to SQLite `action_logs`
/// while redacting credentials and truncating document content so logs stay safe and compact.
class AutomationAuditLogger {
  final Database _db;
  final Uuid _uuid = const Uuid();

  AutomationAuditLogger(this._db);

  static final RegExp _sensitiveKeyPattern = RegExp(
    r'(api[_-]?key|secret|token|password|auth|credential|private)',
    caseSensitive: false,
  );

  static String summarizeArgs(Map<String, dynamic> args) {
    if (args.isEmpty) return '{}';
    final sanitized = <String, dynamic>{};
    for (final entry in args.entries) {
      if (_sensitiveKeyPattern.hasMatch(entry.key)) {
        sanitized[entry.key] = '[REDACTED]';
      } else if (entry.value is String) {
        final s = (entry.value as String).trim();
        sanitized[entry.key] = s.length > 100 ? '${s.substring(0, 100)}...' : s;
      } else {
        sanitized[entry.key] = entry.value;
      }
    }
    return jsonEncode(sanitized);
  }

  Future<ActionLogEntry> recordLog({
    required String actor,
    required String toolName,
    required Map<String, dynamic> args,
    required bool approvalRequired,
    required bool approved,
    required AutomationActionStatus status,
    required String resultSummary,
  }) async {
    final safeResult = resultSummary.length > 260
        ? '${resultSummary.substring(0, 260)}...'
        : resultSummary;
    final entry = ActionLogEntry(
      id: _uuid.v4(),
      actor: actor,
      toolName: toolName,
      argsSummary: summarizeArgs(args),
      approvalRequired: approvalRequired,
      approved: approved,
      status: status.name,
      resultSummary: safeResult,
      createdAt: DateTime.now(),
    );
    await _db.insert(
      'action_logs',
      entry.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return entry;
  }

  Future<List<ActionLogEntry>> getRecentLogs({int limit = 50}) async {
    final rows = await _db.query(
      'action_logs',
      orderBy: 'created_at DESC',
      limit: limit.clamp(1, 200),
    );
    return rows.map(ActionLogEntry.fromMap).toList();
  }

  Future<List<ActionLogEntry>> getLogsForTool(String toolName, {int limit = 25}) async {
    final rows = await _db.query(
      'action_logs',
      where: 'tool_name = ?',
      whereArgs: [toolName],
      orderBy: 'created_at DESC',
      limit: limit.clamp(1, 100),
    );
    return rows.map(ActionLogEntry.fromMap).toList();
  }

  Future<int> pruneOlderThan(DateTime cutoff) async {
    return _db.delete(
      'action_logs',
      where: 'created_at < ?',
      whereArgs: [cutoff.millisecondsSinceEpoch],
    );
  }
}

final automationAuditLoggerProvider = FutureProvider<AutomationAuditLogger>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  return AutomationAuditLogger(db);
});
