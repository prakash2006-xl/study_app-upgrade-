import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/database_provider.dart';

class QuizRecord {
  final String id;
  final String title;
  final String? subjectId;
  final String? topicId;
  final String? documentId;
  final String difficulty;
  final DateTime createdAt;

  const QuizRecord({
    required this.id,
    required this.title,
    this.subjectId,
    this.topicId,
    this.documentId,
    required this.difficulty,
    required this.createdAt,
  });

  factory QuizRecord.fromMap(Map<String, dynamic> map) {
    return QuizRecord(
      id: map['id'] as String,
      title: map['title'] as String,
      subjectId: map['subject_id'] as String?,
      topicId: map['topic_id'] as String?,
      documentId: map['document_id'] as String?,
      difficulty: (map['difficulty'] as String?) ?? 'medium',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }
}

class QuizQuestionRecord {
  final String id;
  final String quizId;
  final String questionType;
  final String prompt;
  final List<String> options;
  final String correctAnswer;
  final String explanation;
  final String? sourceCitation;

  const QuizQuestionRecord({
    required this.id,
    required this.quizId,
    required this.questionType,
    required this.prompt,
    required this.options,
    required this.correctAnswer,
    required this.explanation,
    this.sourceCitation,
  });

  factory QuizQuestionRecord.fromMap(Map<String, dynamic> map) {
    List<String> opts = const [];
    final rawOpts = map['options_json'] as String?;
    if (rawOpts != null && rawOpts.trim().isNotEmpty) {
      try {
        opts = (jsonDecode(rawOpts) as List).map((e) => e.toString()).toList();
      } catch (_) {}
    }
    String? citation;
    final rawRef = map['source_ref_json'] as String?;
    if (rawRef != null && rawRef.trim().isNotEmpty) {
      try {
        final m = jsonDecode(rawRef) as Map<String, dynamic>;
        citation = m['citation']?.toString();
      } catch (_) {}
    }
    return QuizQuestionRecord(
      id: map['id'] as String,
      quizId: map['quiz_id'] as String,
      questionType: map['question_type'] as String,
      prompt: map['prompt'] as String,
      options: opts,
      correctAnswer: map['correct_answer'] as String,
      explanation: (map['explanation'] as String?) ?? '',
      sourceCitation: citation,
    );
  }
}

class QuizAttemptRecord {
  final String id;
  final String quizId;
  final double score;
  final int totalQuestions;
  final Map<String, String> answers;
  final DateTime completedAt;

  const QuizAttemptRecord({
    required this.id,
    required this.quizId,
    required this.score,
    required this.totalQuestions,
    required this.answers,
    required this.completedAt,
  });

  factory QuizAttemptRecord.fromMap(Map<String, dynamic> map) {
    Map<String, String> parsed = const {};
    try {
      final raw = jsonDecode(map['answers_json'] as String);
      if (raw is Map) {
        parsed = raw.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {}
    return QuizAttemptRecord(
      id: map['id'] as String,
      quizId: map['quiz_id'] as String,
      score: (map['score'] as num).toDouble(),
      totalQuestions: (map['total_questions'] as int?) ?? 0,
      answers: parsed,
      completedAt: DateTime.fromMillisecondsSinceEpoch(map['completed_at'] as int),
    );
  }
}

/// Offline Quiz Engine generating MCQ and short-answer assessments directly from
/// indexed document chunks, grading answers, preserving source citations, and
/// updating SQLite `topic_mastery`.
class QuizEngineService {
  final Database _db;
  final Uuid _uuid = const Uuid();

  QuizEngineService(this._db);

  Future<({QuizRecord quiz, List<QuizQuestionRecord> questions})> generateQuiz({
    required String title,
    String? documentId,
    String? topicId,
    String? subjectId,
    String difficulty = 'medium',
    bool includeShortAnswer = true,
    int maxQuestions = 5,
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
    final chunkRows = await _db.rawQuery('''
      SELECT dc.id, dc.document_id, dc.page_number, dc.heading, dc.content, d.title AS doc_title
      FROM document_chunks dc
      INNER JOIN documents d ON d.id = dc.document_id
      $sqlWhere
      ORDER BY dc.page_number ASC, dc.chunk_index ASC
      LIMIT ?
    ''', [...args, maxQuestions * 2]);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final quizId = _uuid.v4();
    final quiz = QuizRecord(
      id: quizId,
      title: title,
      subjectId: subjectId,
      topicId: topicId,
      documentId: documentId,
      difficulty: difficulty,
      createdAt: DateTime.fromMillisecondsSinceEpoch(nowMs),
    );

    final questions = <QuizQuestionRecord>[];
    final extractedFacts = <({String fact, String heading, String citation})>[];

    for (final row in chunkRows) {
      final content = (row['content'] as String).trim();
      final docTitle = row['doc_title'] as String;
      final page = (row['page_number'] as int?) ?? 1;
      final heading = (row['heading'] as String?)?.trim();
      final cite = '[$docTitle, p.$page]';

      final sentences = content
          .replaceAll(RegExp(r'\s+'), ' ')
          .split(RegExp(r'(?<=[.!?])\s+'))
          .map((s) => s.trim())
          .where((s) => s.length >= 20 && !s.startsWith('[Formulas]') && !s.startsWith('[Tables]'))
          .take(3)
          .toList();

      if (sentences.isEmpty && content.isNotEmpty) {
        sentences.add(content);
      }

      for (final sentence in sentences) {
        final normalizedFact =
            sentence.length > 160 ? '${sentence.substring(0, 160)}...' : sentence;
        if (extractedFacts.any((f) => f.fact == normalizedFact)) continue;
        extractedFacts.add((
          fact: normalizedFact,
          heading: heading != null && heading.isNotEmpty ? heading : docTitle,
          citation: cite,
        ));
      }
    }

    for (int i = 0; i < extractedFacts.length && questions.length < maxQuestions; i++) {
      final item = extractedFacts[i];
      final isShort = includeShortAnswer && (i % 2 == 1);

      if (isShort) {
        questions.add(
          QuizQuestionRecord(
            id: _uuid.v4(),
            quizId: quizId,
            questionType: 'short_answer',
            prompt: 'Briefly explain the concept "${item.heading}" based on your study material.',
            options: const [],
            correctAnswer: item.fact,
            explanation: 'Grounded in ${item.citation}: ${item.fact}',
            sourceCitation: item.citation,
          ),
        );
      } else {
        final distractors = <String>[];
        for (int j = 0; j < extractedFacts.length; j++) {
          if (j != i && extractedFacts[j].fact != item.fact) {
            distractors.add(extractedFacts[j].fact);
          }
          if (distractors.length >= 2) break;
        }
        while (distractors.length < 2) {
          distractors.add(
            distractors.isEmpty
                ? 'None of the studied topics describe this relationship.'
                : 'The system only executes under static constant conditions.',
          );
        }
        final options = [item.fact, ...distractors]..sort();
        questions.add(
          QuizQuestionRecord(
            id: _uuid.v4(),
            quizId: quizId,
            questionType: 'mcq',
            prompt: 'Which statement accurately describes "${item.heading}"?',
            options: options,
            correctAnswer: item.fact,
            explanation: 'Verified from ${item.citation}.',
            sourceCitation: item.citation,
          ),
        );
      }
    }

    await _db.transaction((txn) async {
      await txn.insert('quizzes', {
        'id': quiz.id,
        'title': quiz.title,
        'subject_id': quiz.subjectId,
        'topic_id': quiz.topicId,
        'document_id': quiz.documentId,
        'difficulty': quiz.difficulty,
        'created_at': nowMs,
      });
      for (final q in questions) {
        await txn.insert('quiz_questions', {
          'id': q.id,
          'quiz_id': quizId,
          'question_type': q.questionType,
          'prompt': q.prompt,
          'options_json': jsonEncode(q.options),
          'correct_answer': q.correctAnswer,
          'explanation': q.explanation,
          'source_ref_json': jsonEncode({'citation': q.sourceCitation}),
        });
      }
    });

    return (quiz: quiz, questions: questions);
  }

  Future<QuizAttemptRecord> submitAttempt({
    required String quizId,
    required Map<String, String> userAnswers,
  }) async {
    final questions = await getQuestionsForQuiz(quizId);
    final quizRows = await _db.query('quizzes', where: 'id = ?', whereArgs: [quizId], limit: 1);
    final String? topicId = quizRows.isNotEmpty ? quizRows.first['topic_id'] as String? : null;

    double earned = 0.0;
    int mistakes = 0;
    for (final q in questions) {
      final submitted = (userAnswers[q.id] ?? '').trim();
      if (q.questionType == 'mcq') {
        if (submitted == q.correctAnswer) {
          earned += 1.0;
        } else {
          mistakes++;
        }
      } else {
        final refWords = q.correctAnswer
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
            .split(RegExp(r'\s+'))
            .where((w) => w.length >= 4)
            .toSet();
        final subLower = submitted.toLowerCase();
        if (refWords.isNotEmpty) {
          final hits = refWords.where(subLower.contains).length;
          final ratio = hits / refWords.length;
          if (ratio >= 0.4) {
            earned += ratio.clamp(0.4, 1.0);
          } else {
            mistakes++;
          }
        }
      }
    }

    final attempt = QuizAttemptRecord(
      id: _uuid.v4(),
      quizId: quizId,
      score: questions.isEmpty ? 0.0 : (earned / questions.length),
      totalQuestions: questions.length,
      answers: userAnswers,
      completedAt: DateTime.now(),
    );

    await _db.insert('quiz_attempts', {
      'id': attempt.id,
      'quiz_id': attempt.quizId,
      'score': attempt.score,
      'total_questions': attempt.totalQuestions,
      'answers_json': jsonEncode(attempt.answers),
      'completed_at': attempt.completedAt.millisecondsSinceEpoch,
    });

    if (topicId != null && topicId.isNotEmpty) {
      await _updateTopicMasteryFromQuiz(
        topicId: topicId,
        accuracy: attempt.score,
        mistakesAdded: mistakes,
      );
    }

    return attempt;
  }

  Future<void> _updateTopicMasteryFromQuiz({
    required String topicId,
    required double accuracy,
    required int mistakesAdded,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final existing = await _db.query('topic_mastery', where: 'topic_id = ?', whereArgs: [topicId], limit: 1);
    if (existing.isEmpty) {
      await _db.insert('topic_mastery', {
        'id': _uuid.v4(),
        'topic_id': topicId,
        'mastery_score': accuracy,
        'quiz_accuracy': accuracy,
        'flashcard_retention': 0.0,
        'mistake_count': mistakesAdded,
        'last_studied_at': nowMs,
        'updated_at': nowMs,
      });
    } else {
      final row = existing.first;
      final prevMistakes = (row['mistake_count'] as int?) ?? 0;
      final retention = (row['flashcard_retention'] as num?)?.toDouble() ?? 0.0;
      final blendedMastery = retention > 0 ? (0.6 * accuracy + 0.4 * retention) : accuracy;
      await _db.update(
        'topic_mastery',
        {
          'mastery_score': blendedMastery.clamp(0.0, 1.0),
          'quiz_accuracy': accuracy,
          'mistake_count': prevMistakes + mistakesAdded,
          'last_studied_at': nowMs,
          'updated_at': nowMs,
        },
        where: 'topic_id = ?',
        whereArgs: [topicId],
      );
    }
  }

  Future<List<QuizRecord>> getAllQuizzes() async {
    final rows = await _db.query('quizzes', orderBy: 'created_at DESC');
    return rows.map(QuizRecord.fromMap).toList();
  }

  Future<List<QuizQuestionRecord>> getQuestionsForQuiz(String quizId) async {
    final rows = await _db.query('quiz_questions', where: 'quiz_id = ?', whereArgs: [quizId]);
    return rows.map(QuizQuestionRecord.fromMap).toList();
  }

  Future<List<QuizAttemptRecord>> getAttemptsForQuiz(String quizId) async {
    final rows = await _db.query(
      'quiz_attempts',
      where: 'quiz_id = ?',
      whereArgs: [quizId],
      orderBy: 'completed_at DESC',
    );
    return rows.map(QuizAttemptRecord.fromMap).toList();
  }
}

final quizEngineServiceProvider = FutureProvider<QuizEngineService>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  return QuizEngineService(db);
});
