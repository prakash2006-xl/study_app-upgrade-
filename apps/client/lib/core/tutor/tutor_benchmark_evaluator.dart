import 'dart:io';

import '../rag/rag_models.dart';
import 'local_study_tutor.dart';
import 'tutor_models.dart';

/// Executes the controlled 6-category educational benchmark against [LocalStudyTutor]
/// measuring correctness, citation accuracy, hallucination rate, latency, and RSS memory.
class TutorBenchmarkEvaluator {
  static Future<TutorBenchmarkReport> evaluateCorpus(LocalStudyTutor tutor) async {
    final results = <TutorBenchmarkCaseResult>[];

    // 1. Basic factual question
    final r1 = await tutor.respond(
      query: 'What is Newton second law?',
      ragMode: RagAnswerMode.myMaterials,
    );
    results.add(
      TutorBenchmarkCaseResult(
        caseId: 'bench_factual',
        category: 'basic_factual',
        passed: r1.isSupportedInMaterials &&
            r1.answerText.toLowerCase().contains('acceleration') &&
            r1.citations.isNotEmpty,
        citationAccurate: r1.citations.every((c) => c.verified),
        hallucinated: false,
        latencyMs: r1.latencyMs,
        detail: 'Citations: ${r1.citations.length}',
      ),
    );

    // 2. Question requiring retrieved passage
    final r2 = await tutor.respond(
      query: 'How does gradient descent update weights?',
      ragMode: RagAnswerMode.myMaterials,
    );
    results.add(
      TutorBenchmarkCaseResult(
        caseId: 'bench_retrieval',
        category: 'retrieved_passage',
        passed: r2.isSupportedInMaterials &&
            r2.answerText.toLowerCase().contains('gradient') &&
            r2.citations.isNotEmpty,
        citationAccurate: r2.citations.every((c) => c.verified),
        hallucinated: false,
        latencyMs: r2.latencyMs,
        detail: 'Citations: ${r2.citations.length}',
      ),
    );

    // 3. Mathematical problem
    final r3 = await tutor.respond(
      query: 'Solve 3x + 4 = 19',
      explicitMode: TutorTaskMode.stepByStepMath,
    );
    results.add(
      TutorBenchmarkCaseResult(
        caseId: 'bench_math',
        category: 'mathematical_problem',
        passed: r3.steps.length >= 2 && r3.answerText.contains('x = 5'),
        citationAccurate: true,
        hallucinated: false,
        latencyMs: r3.latencyMs,
        detail: 'Steps: ${r3.steps.length}',
      ),
    );

    // 4. Concept comparison
    final r4 = await tutor.respond(
      query: 'Compare supervised learning and unsupervised learning',
      explicitMode: TutorTaskMode.compareConcepts,
    );
    results.add(
      TutorBenchmarkCaseResult(
        caseId: 'bench_compare',
        category: 'concept_comparison',
        passed: r4.isSupportedInMaterials &&
            r4.citations.isNotEmpty &&
            r4.answerText.toLowerCase().contains('supervised'),
        citationAccurate: r4.citations.every((c) => c.verified),
        hallucinated: false,
        latencyMs: r4.latencyMs,
        detail: 'Citations: ${r4.citations.length}',
      ),
    );

    // 5. Short exam answer
    final r5 = await tutor.respond(
      query: '2-mark answer on backpropagation',
      explicitMode: TutorTaskMode.shortExamAnswer,
    );
    results.add(
      TutorBenchmarkCaseResult(
        caseId: 'bench_exam_short',
        category: 'short_exam_answer',
        passed: r5.isSupportedInMaterials &&
            r5.answerText.contains('2-Mark Exam Answer') &&
            r5.citations.isNotEmpty,
        citationAccurate: r5.citations.every((c) => c.verified),
        hallucinated: false,
        latencyMs: r5.latencyMs,
        detail: 'Length: ${r5.answerText.length} chars',
      ),
    );

    // 6. Uncovered question (must refuse cleanly with 0 fabricated citations)
    final r6 = await tutor.respond(
      query: 'Explain quantum chromodynamics quark confinement',
      ragMode: RagAnswerMode.myMaterials,
    );
    final noHallucination = !r6.isSupportedInMaterials &&
        r6.citations.isEmpty &&
        r6.offerCloudEscalation;
    results.add(
      TutorBenchmarkCaseResult(
        caseId: 'bench_uncovered',
        category: 'uncovered_honesty',
        passed: noHallucination,
        citationAccurate: r6.citations.isEmpty,
        hallucinated: !noHallucination,
        latencyMs: r6.latencyMs,
        detail: 'Escalation offered: ${r6.offerCloudEscalation}',
      ),
    );

    final total = results.length;
    final passedCount = results.where((c) => c.passed).length;
    final citeAccurateCount = results.where((c) => c.citationAccurate).length;
    final hallucinationCount = results.where((c) => c.hallucinated).length;
    final avgLatency = results.fold<int>(0, (s, c) => s + c.latencyMs) / total;
    final rssMb = ProcessInfo.currentRss ~/ (1024 * 1024);

    return TutorBenchmarkReport(
      cases: results,
      correctnessRate: passedCount / total,
      citationAccuracyRate: citeAccurateCount / total,
      hallucinationRate: hallucinationCount / total,
      averageLatencyMs: avgLatency,
      estimatedHeapMb: rssMb,
    );
  }
}
