enum SyllabusCoverageState {
  covered,
  partial,
  missing,
}

class TopicHealthSnapshot {
  final String topicId;
  final String topicName;
  final String? subjectName;
  final double masteryScore;
  final double quizAccuracy;
  final double flashcardRetention;
  final int mistakeCount;
  final int linkedDocumentsCount;
  final int indexedDocumentsCount;
  final int flashcardCount;
  final SyllabusCoverageState coverageState;
  final bool needsRevision;
  final bool insufficientPractice;
  final DateTime? lastStudiedAt;

  const TopicHealthSnapshot({
    required this.topicId,
    required this.topicName,
    this.subjectName,
    required this.masteryScore,
    required this.quizAccuracy,
    required this.flashcardRetention,
    required this.mistakeCount,
    required this.linkedDocumentsCount,
    required this.indexedDocumentsCount,
    required this.flashcardCount,
    required this.coverageState,
    required this.needsRevision,
    required this.insufficientPractice,
    this.lastStudiedAt,
  });

  bool get isWeak => masteryScore < 0.6 || mistakeCount >= 2;
}

class ExamReadinessEstimate {
  final double pointEstimate; // 0.0 .. 1.0
  final double lowerBound;
  final double upperBound;
  final double uncertaintyMargin;
  final double dataCompleteness; // 0.0 .. 1.0
  final bool hasSufficientData;
  final String uncertaintyExplanation;
  final Map<String, double> componentScores;

  const ExamReadinessEstimate({
    required this.pointEstimate,
    required this.lowerBound,
    required this.upperBound,
    required this.uncertaintyMargin,
    required this.dataCompleteness,
    required this.hasSufficientData,
    required this.uncertaintyExplanation,
    required this.componentScores,
  });
}

class StudyRecommendation {
  final int priority; // 1 = urgent, 2 = medium, 3 = low
  final String category; // weak_topic, repeated_mistakes, missing_material, revision_due, practice_needed
  final String title;
  final String rationale;
  final String? topicId;

  const StudyRecommendation({
    required this.priority,
    required this.category,
    required this.title,
    required this.rationale,
    this.topicId,
  });
}

class StudentIntelligenceSnapshot {
  final int totalTopics;
  final double overallQuizAccuracy;
  final int quizAttemptCount;
  final double overallRetention;
  final int totalFlashcards;
  final double revisionCompletionRate;
  final int totalRevisionItems;
  final int studyConsistencyDays7d;
  final int studySecondsToday;
  final double syllabusCoverageRate;
  final List<TopicHealthSnapshot> topicHealth;
  final List<TopicHealthSnapshot> weakTopics;
  final List<TopicHealthSnapshot> repeatedMistakeTopics;
  final List<TopicHealthSnapshot> topicsNeedingRevision;
  final List<TopicHealthSnapshot> missingMaterialTopics;
  final List<TopicHealthSnapshot> insufficientPracticeTopics;
  final List<StudyRecommendation> recommendations;
  final ExamReadinessEstimate readiness;

  const StudentIntelligenceSnapshot({
    required this.totalTopics,
    required this.overallQuizAccuracy,
    required this.quizAttemptCount,
    required this.overallRetention,
    required this.totalFlashcards,
    required this.revisionCompletionRate,
    required this.totalRevisionItems,
    required this.studyConsistencyDays7d,
    required this.studySecondsToday,
    required this.syllabusCoverageRate,
    required this.topicHealth,
    required this.weakTopics,
    required this.repeatedMistakeTopics,
    required this.topicsNeedingRevision,
    required this.missingMaterialTopics,
    required this.insufficientPracticeTopics,
    required this.recommendations,
    required this.readiness,
  });
}
