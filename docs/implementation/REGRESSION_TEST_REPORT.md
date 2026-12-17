# Regression & Baseline Test Report — Study Mastery

**Date:** 2026-12-17  
**Checkpoint Commit:** `01b0f7e` (Phase 7) + Phase 8 Working Tree (`ExamEngineService`, `QuizEngineService`, `FlashcardEngineService`, `RevisionPlannerService`, `KnowledgeWorkspaceService`, `LearningOsScreen`)  
**Test Environment:** Fedora Linux 45 x86_64, Flutter `3.50.3`, Dart `3.14.3`, Temurin JDK `21.0.13.1+2-LTS`, AGP `9.1.1`, `sqflite_common_ffi 2.4.2+1`

---

## 1. Summary of Executed Checks (Phase 8 Verification)

| Suite / Command | Scope | Result | Pass / Fail Count | Notes |
|---|---|---|---|---|
| `flutter test` (full suite) | All 11 test files including `learning_os_test.dart` | **PASSED** | **`41 / 41` passed (`0` failed)** | Includes `2/2` new Phase 8 Learning OS suites (`00:09 +41: All tests passed!`) |
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | `apps/client/lib/` & `test/` | **PASSED (0 errors)** | `0` errors (`187` info/warning lints) | Verified after final Phase 8 edit |
| `flutter build apk --debug` | Android debug APK build (`assembleDebug`) | **PASSED** | **Exit `0`** | Built `build/app/outputs/flutter-apk/app-debug.apk` (`27.3s`) |

---

## 2. Phase 8 Capabilities Verified in Tests

- **Exam Engine (`2`, `5`, `10`, `16` marks):** Preserves source terminology, equations (`w^T x + b = 0`), flowchart outlines, and `[Title, p.N]` citations offline.
- **Quiz Engine & Mastery Updates:** Generates MCQ + short-answer questions directly from indexed chunks (`sourceCitation` intact), grades attempts into `quiz_attempts`, and updates `topic_mastery`.
- **SM-2 Flashcards, Revision Planner & Knowledge Workspace:** Verifies automated extraction, manual edit, SM-2 intervals (`1d -> 6d -> lapse reset`), weak-card tracking, weak-topic priority scheduling & rescheduling, cited Formula Sheets, Mermaid concept graphs, and editable Quick Notes.

---

## 3. Regressions Introduced

- **None detected.** All 41 tests across all 11 test files pass, `flutter analyze` reports 0 errors, and `app-debug.apk` compiles cleanly.
