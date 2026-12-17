# Regression & Baseline Test Report — Study Mastery

**Date:** 2026-12-17  
**Checkpoint Commit:** `31b079b` (Phase 6) + Phase 7 Working Tree (`LocalStudyTutor`, `MathReasoningHelper`, `TutorBenchmarkEvaluator`)  
**Test Environment:** Fedora Linux 45 x86_64, Flutter `3.50.3`, Dart `3.14.3`, Temurin JDK `21.0.13.1+2-LTS`, AGP `9.1.1`, `sqflite_common_ffi 2.4.2+1`

---

## 1. Summary of Executed Checks (Phase 7 Verification)

| Suite / Command | Scope | Result | Pass / Fail Count | Notes |
|---|---|---|---|---|
| `flutter test` (full suite) | All 10 test files including `local_tutor_test.dart` | **PASSED** | **`39 / 39` passed (`0` failed)** | Includes `3/3` new Phase 7 suites (`00:12 +39: All tests passed!`) |
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | `apps/client/lib/` & `test/` | **PASSED (0 errors)** | `0` errors (`184` info/warning lints) | Verified after final Phase 7 edit |
| `flutter build apk --debug` | Android debug APK build (`assembleDebug`) | **PASSED** | **Exit `0`** | Built `build/app/outputs/flutter-apk/app-debug.apk` (`39.2s`) |

---

## 2. Phase 7 Capabilities Verified in Tests

- **Deterministic Step-by-Step Math Reasoning:** Linear equations (`2x + 5 = 15`), quadratics (`x^2 - 5x + 6 = 0`), polynomial power-rule derivatives (`3x^2 + 4x - 5`), percentages, arithmetic precedence, and honest limitation flagging for out-of-scope advanced calculus proofs (`exceedsLocalMathScope == true`).
- **Offline Study Modes & Follow-Up Persistence:** Verified chapter summary, `2-mark`/`5-mark` exam answers preserving source terminology, flashcard & quiz drafting, student answer grading (`gradeStudentAnswer`), and SQLite `conversations`/`messages` follow-up resolution (`"make flashcards from that"`).
- **Controlled 6-Category Educational Benchmark (`TutorBenchmarkEvaluator`):** Achieved `1.0` correctness rate, `1.0` citation accuracy rate, and `0.0` hallucination rate across factual, passage retrieval, math, comparison, short exam, and uncovered honesty cases.

---

## 3. Regressions Introduced

- **None detected.** All 39 tests across all 10 test files pass, `flutter analyze` reports 0 errors, and `app-debug.apk` compiles cleanly.
