import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'ai_gateway_models.dart';

/// Persists AI inference telemetry and enforces daily cloud token/request budgets
/// in the SQLite `ai_usage` table.
class UsageManager {
  final Database _db;
  final Uuid _uuid = const Uuid();

  UsageManager(this._db);

  Future<void> recordUsage({
    required String provider,
    String? modelId,
    required String mode,
    required int promptTokens,
    required int completionTokens,
    required int latencyMs,
    DateTime? timestamp,
  }) async {
    final now = timestamp ?? DateTime.now();
    await _db.insert('ai_usage', {
      'id': _uuid.v4(),
      'provider': provider,
      'model_id': modelId,
      'mode': mode,
      'prompt_tokens': promptTokens,
      'completion_tokens': completionTokens,
      'latency_ms': latencyMs,
      'created_at': now.millisecondsSinceEpoch,
    });
  }

  Future<AiUsageSummary> getUsageSummary({DateTime? forDay}) async {
    final refDay = forDay ?? DateTime.now();
    final startOfDayMs = DateTime(refDay.year, refDay.month, refDay.day).millisecondsSinceEpoch;

    final todayRows = await _db.query(
      'ai_usage',
      where: 'created_at >= ?',
      whereArgs: [startOfDayMs],
    );

    int cloudRequests = 0;
    int cloudTokens = 0;
    int localRequests = 0;

    for (final row in todayRows) {
      final provider = (row['provider'] as String?) ?? '';
      final pTokens = (row['prompt_tokens'] as int?) ?? 0;
      final cTokens = (row['completion_tokens'] as int?) ?? 0;
      if (provider.toLowerCase().contains('cloud')) {
        cloudRequests++;
        cloudTokens += pTokens + cTokens;
      } else {
        localRequests++;
      }
    }

    final totalCountResult = await _db.rawQuery('SELECT COUNT(*) AS cnt FROM ai_usage');
    final total = Sqflite.firstIntValue(totalCountResult) ?? 0;

    return AiUsageSummary(
      todayCloudRequests: cloudRequests,
      todayCloudTokens: cloudTokens,
      todayLocalRequests: localRequests,
      totalRecordedRequests: total,
    );
  }

  Future<bool> hasCloudBudgetRemaining(AiGatewayConfig config) async {
    final summary = await getUsageSummary();
    return summary.todayCloudRequests < config.dailyCloudRequestBudget &&
        summary.todayCloudTokens < config.dailyCloudTokenBudget;
  }
}
