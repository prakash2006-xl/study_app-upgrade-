import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/database_provider.dart';

class FlashcardRecord {
  final String id;
  final String? topicId;
  final String? documentId;
  final String front;
  final String back;
  final double easeFactor;
  final int intervalDays;
  final int repetitions;
  final DateTime nextReviewAt;
  final int lapses;
  final DateTime updatedAt;

  const FlashcardRecord({
    required this.id,
    this.topicId,
    this.documentId,
    required this.front,
    required this.back,
    this.easeFactor = 2.5,
    this.intervalDays = 1,
    this.repetitions = 0,
    required this.nextReviewAt,
    this.lapses = 0,
    required this.updatedAt,
  });

  bool get isWeakCard => lapses >= 2 || easeFactor < 2.0;

  factory FlashcardRecord.fromMap(Map<String, dynamic> map) {
    return FlashcardRecord(
      id: map['id'] as String,
      topicId: map['topic_id'] as String?,
      documentId: map['document_id'] as String?,
      front: map['front'] as String,
      back: map['back'] as String,
      easeFactor: (map['ease_factor'] as num?)?.toDouble() ?? 2.5,
      intervalDays: (map['interval_days'] as int?) ?? 1,
      repetitions: (map['repetitions'] as int?) ?? 0,
      nextReviewAt: DateTime.fromMillisecondsSinceEpoch(map['next_review_at'] as int),
      lapses: (map['lapses'] as int?) ?? 0,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'topic_id': topicId,
      'document_id': documentId,
      'front': front,
      'back': back,
      'ease_factor': easeFactor,
      'interval_days': intervalDays,
      'repetitions': repetitions,
      'next_review_at': nextReviewAt.millisecondsSinceEpoch,
      'lapses': lapses,
      'updated_at': updatedAt.millisecondsSinceEpoch,
    };
  }
}

/// Manages automated flashcard extraction, manual creation/editing, SM-2 spaced
/// repetition scheduling, and weak-card tracking in SQLite `flashcards`.
class FlashcardEngineService {
  final Database _db;
  final Uuid _uuid = const Uuid();

  FlashcardEngineService(this._db);

  Future<FlashcardRecord> createFlashcard({
    required String front,
    required String back,
    String? topicId,
    String? documentId,
  }) async {
    final now = DateTime.now();
    final card = FlashcardRecord(
      id: _uuid.v4(),
      topicId: topicId,
      documentId: documentId,
      front: front.trim(),
      back: back.trim(),
      nextReviewAt: now,
      updatedAt: now,
    );
    await _db.insert('flashcards', card.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    return card;
  }

  Future<void> updateFlashcard({
    required String id,
    required String front,
    required String back,
  }) async {
    await _db.update(
      'flashcards',
      {
        'front': front.trim(),
        'back': back.trim(),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<FlashcardRecord>> generateFromDocuments({
    String? documentId,
    String? topicId,
    int maxCards = 6,
  }) async {
    final whereClauses = <String>[];
    final args = <Object?>[];
    if (documentId != null) {
      whereClauses.add('dc.document_id = ?');
      args.add(documentId);
    }
    if (topicId != null) {
      whereClauses.add(
        'EXISTS (SELECT 1 FROM document_topics dt WHERE dt.document_id = dc.document_id AND dt.topic_id = ?)',
      );
      args.add(topicId);
    }
    final sqlWhere = whereClauses.isEmpty ? '' : 'WHERE ${whereClauses.join(' AND ')}';
    final rows = await _db.rawQuery('''
      SELECT dc.document_id, dc.page_number, dc.heading, dc.content, d.title AS doc_title
      FROM document_chunks dc
      INNER JOIN documents d ON d.id = dc.document_id
      $sqlWhere
      ORDER BY dc.page_number ASC, dc.chunk_index ASC
      LIMIT ?
    ''', [...args, maxCards]);

    final created = <FlashcardRecord>[];
    for (final row in rows) {
      final docId = row['document_id'] as String;
      final docTitle = row['doc_title'] as String;
      final page = (row['page_number'] as int?) ?? 1;
      final heading = (row['heading'] as String?)?.trim();
      final content = (row['content'] as String).trim();
      final firstSentence = content
          .replaceAll(RegExp(r'\s+'), ' ')
          .split(RegExp(r'(?<=[.!?])\s+'))
          .map((s) => s.trim())
          .firstWhere((s) => s.length >= 12, orElse: () => content);

      final card = await createFlashcard(
        topicId: topicId,
        documentId: docId,
        front: heading != null && heading.isNotEmpty
            ? 'Define / Explain: $heading [$docTitle, p.$page]'
            : 'Key Concept from $docTitle (p.$page)',
        back: '$firstSentence [$docTitle, p.$page]',
      );
      created.add(card);
    }
    return created;
  }

  /// Applies SM-2 spaced-repetition update for [quality] in 0..5.
  Future<FlashcardRecord> reviewFlashcard(String id, int quality, {DateTime? nowOverride}) async {
    final clampedQ = quality.clamp(0, 5);
    final rows = await _db.query('flashcards', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) {
      throw StateError('Flashcard $id not found.');
    }
    final current = FlashcardRecord.fromMap(rows.first);
    final now = nowOverride ?? DateTime.now();

    double nextEase = current.easeFactor +
        (0.1 - (5 - clampedQ) * (0.08 + (5 - clampedQ) * 0.02));
    nextEase = math.max(1.3, nextEase);

    int nextReps;
    int nextInterval;
    int nextLapses = current.lapses;

    if (clampedQ < 3) {
      nextReps = 0;
      nextInterval = 1;
      nextLapses++;
    } else {
      nextReps = current.repetitions + 1;
      if (nextReps == 1) {
        nextInterval = 1;
      } else if (nextReps == 2) {
        nextInterval = 6;
      } else {
        nextInterval = (current.intervalDays * nextEase).round().clamp(1, 365);
      }
    }

    final nextReviewAt = now.add(Duration(days: nextInterval));
    final updated = FlashcardRecord(
      id: current.id,
      topicId: current.topicId,
      documentId: current.documentId,
      front: current.front,
      back: current.back,
      easeFactor: nextEase,
      intervalDays: nextInterval,
      repetitions: nextReps,
      nextReviewAt: nextReviewAt,
      lapses: nextLapses,
      updatedAt: now,
    );

    await _db.update('flashcards', updated.toMap(), where: 'id = ?', whereArgs: [id]);

    if (current.topicId != null && current.topicId!.isNotEmpty) {
      await _updateTopicRetention(current.topicId!, now);
    }

    return updated;
  }

  Future<void> _updateTopicRetention(String topicId, DateTime now) async {
    final cards = await _db.query('flashcards', where: 'topic_id = ?', whereArgs: [topicId]);
    if (cards.isEmpty) return;
    final parsed = cards.map(FlashcardRecord.fromMap).toList();
    final strong = parsed.where((c) => c.repetitions >= 1 && !c.isWeakCard).length;
    final retention = (strong / parsed.length).clamp(0.0, 1.0);
    final nowMs = now.millisecondsSinceEpoch;

    final existing = await _db.query('topic_mastery', where: 'topic_id = ?', whereArgs: [topicId], limit: 1);
    if (existing.isEmpty) {
      await _db.insert('topic_mastery', {
        'id': _uuid.v4(),
        'topic_id': topicId,
        'mastery_score': retention,
        'quiz_accuracy': 0.0,
        'flashcard_retention': retention,
        'mistake_count': parsed.fold<int>(0, (s, c) => s + c.lapses),
        'last_studied_at': nowMs,
        'updated_at': nowMs,
      });
    } else {
      final row = existing.first;
      final quizAcc = (row['quiz_accuracy'] as num?)?.toDouble() ?? 0.0;
      final blended = quizAcc > 0 ? (0.6 * quizAcc + 0.4 * retention) : retention;
      await _db.update(
        'topic_mastery',
        {
          'mastery_score': blended.clamp(0.0, 1.0),
          'flashcard_retention': retention,
          'last_studied_at': nowMs,
          'updated_at': nowMs,
        },
        where: 'topic_id = ?',
        whereArgs: [topicId],
      );
    }
  }

  Future<List<FlashcardRecord>> getDueFlashcards({DateTime? asOf}) async {
    final cutoffMs = (asOf ?? DateTime.now()).millisecondsSinceEpoch;
    final rows = await _db.query(
      'flashcards',
      where: 'next_review_at <= ?',
      whereArgs: [cutoffMs],
      orderBy: 'lapses DESC, next_review_at ASC',
    );
    return rows.map(FlashcardRecord.fromMap).toList();
  }

  Future<List<FlashcardRecord>> getAllFlashcards() async {
    final rows = await _db.query('flashcards', orderBy: 'updated_at DESC');
    return rows.map(FlashcardRecord.fromMap).toList();
  }

  Future<List<FlashcardRecord>> getWeakFlashcards() async {
    final all = await getAllFlashcards();
    return all.where((c) => c.isWeakCard).toList();
  }
}

final flashcardEngineServiceProvider = FutureProvider<FlashcardEngineService>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  return FlashcardEngineService(db);
});
