# Regression & Baseline Test Report — Study Mastery

**Date:** 2026-12-17  
**Checkpoint Commit:** `162a872` (Phase 3) + Phase 4 Working Tree (`LocalRagEngine`, `HybridRetriever`, `PromptInjectionGuard`, `RagModeBar`)  
**Test Environment:** Fedora Linux 45 x86_64, Flutter `3.50.3`, Dart `3.14.3`, Temurin JDK `21.0.13.1+2-LTS`, AGP `9.1.1`, `sqflite_common_ffi 2.4.2+1`

---

## 1. Summary of Executed Checks (Phase 4 Verification)

| Suite / Command | Scope | Result | Pass / Fail Count | Notes |
|---|---|---|---|---|
| `flutter test` (full suite) | `upgrades_test.dart` + `database_migration_test.dart` + `family_insights_test.dart` + `widget_test.dart` + `metadata_manifest_test.dart` + `document_ingestion_test.dart` + `rag_engine_test.dart` | **PASSED** | **`31 / 31` passed (`0` failed)** | Includes `3/3` new Phase 4 RAG suites (`00:06 +31: All tests passed!`) |
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | `apps/client/lib/` & `test/` | **PASSED (0 errors)** | `0` errors (`175` info/warning lints) | Verified after final Phase 4 edit |
| `flutter build apk --debug` | Android debug APK build (`assembleDebug`) | **PASSED** | **Exit `0`** | Built `build/app/outputs/flutter-apk/app-debug.apk` (`42.3s`) |

---

## 2. Phase 4 Capabilities Verified in Tests

- **Grounded Answer Modes (`My Materials`, `Learn More`, `Research`):** Verified strict material grounding + page-level `[Title, p.N]` citations, honest unsupported-question refusal, separate supplementary explanations, and permission-gated external research fallback.
- **Hybrid Retrieval & Bounded Context:** Verified SQLite `FTS5` + parameterized `LIKE` + metadata/topic boosting + optional `embeddings` Float32 cosine scoring + duplicate passage suppression + strict `maxContextTokens` enforcement + cross-document comparison.
- **Security & Citation Validation:** Verified prompt-injection neutralization (`[UNTRUSTED_DIRECTIVE_NEUTRALIZED]`), cloud-permission isolation (`allowCloudAi == false`), and rejection of unverified/fabricated citations.

---

## 3. Regressions Introduced

- **None detected.** All 31 tests across all 7 test files pass, `flutter analyze` has 0 errors, and `app-debug.apk` compiles cleanly.
