# Regression & Baseline Test Report — Study Mastery

**Date:** 2026-12-17  
**Checkpoint Commit:** `3d2701d` (Phase 9) + Phase 10 Working Tree (`KnowledgeGraphService`, `SyllabusIntelligenceService`, `'Syllabus & Graph'` tab in `LearningOsScreen`)  
**Test Environment:** Fedora Linux 45 x86_64, Flutter `3.50.3`, Dart `3.14.3`, Temurin JDK `21.0.13.1+2-LTS`, AGP `9.1.1`, `sqflite_common_ffi 2.4.2+1`

---

## 1. Summary of Executed Checks (Phase 10 Verification)

| Suite / Command | Scope | Result | Pass / Fail Count | Notes |
|---|---|---|---|---|
| `flutter test` (full suite) | All 13 test files including `knowledge_graph_syllabus_test.dart` | **PASSED** | **`45 / 45` passed (`0` failed)** | Verified (`00:14 +45: All tests passed!`) |
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | `apps/client/lib/` & `test/` | **PASSED (0 errors)** | `0` errors (`197` info/warning lints) | Verified after final Phase 10 edit |
| `flutter build apk --debug` | Android debug APK build (`assembleDebug`) | **PASSED** | **Exit `0`** | Built `build/app/outputs/flutter-apk/app-debug.apk` (`29.8s`) |

---

## 2. Phase 10 Capabilities Verified in Tests

- **Syllabus Import & Editable Coverage Mapping:** Verifies parsing unit/topic/subtopic syllabus structures into SQLite, auto-mapping documents to syllabus topics with confidence scores, classifying coverage (`covered`, `partiallyCovered`, `missing`, `insufficientMaterial`), confirming low-confidence mappings, renaming topics, and removing mappings.
- **Persistent Knowledge Graph & Q&A:** Verifies persisting typed relationships (`prerequisite`, `related_to`, `part_of`, `contrasts_with`, `explained_by`, `requires_revision`) into `knowledge_relationships`, syncing with `manifest.json`, transitive prerequisite/dependent queries, missing-material queries, and practice-gap queries.

---

## 3. Regressions Introduced

- **None detected.** All 45 tests pass, `flutter analyze` has 0 errors, and `app-debug.apk` compiles cleanly.
