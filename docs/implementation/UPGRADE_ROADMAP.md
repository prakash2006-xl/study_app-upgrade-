# Proposed Upgrade Roadmap — Study Mastery

**Date:** 2026-12-17  
**Baseline Commit:** `95d7833`  
**Status:** `AWAITING APPROVAL` (Proposed sequence ready for user review before Phase 2)

---

## 1. Guiding Constraints

1. **Zero destructive rewrites:** Preserve `MainShell`, `go_router` routes, Riverpod providers, all 18 existing SQLite v4 tables, `FamilyInsights` native Kotlin services, `SeriousStudyScreen` vector drawing, `ScribbleScreen`, `MusicScreen`, `Tasks`, `Calendar`, `Notes`, `Alarms`, and `Focus`.
2. **Immediate safety & preservation fixes first:** Before adding complex AI/RAG features, stop in-place PDF overwriting (`LocalPdfExportService`), copy imported files into private `Original_PDFs/`, fix `annotationRepositoryProvider`, and remove the hardcoded `GROQ_API_KEY` from `apps/ai_server/core/config.py`.
3. **Toolchain prerequisite:** Installing Flutter SDK + Android SDK/NDK on this host (or running builds in an environment that has them) is required to run `flutter analyze`, `flutter test`, and Android APK builds.

---

## 2. Recommended Phased Execution Sequence

### Prerequisite / Environment Unblock (Before or Parallel with Phase 2)
- Install Flutter SDK (`>= 3.13.1` Dart SDK constraint in `pubspec.yaml`), Android SDK/command-line tools (`adb`, `sdkmanager`, NDK for native runtime evaluation), and a Python virtualenv in `apps/ai_server` with complete `requirements.txt` dependencies.
- Verify baseline `flutter analyze`, fix stale test string in `test/widget_test.dart`, and verify `test/family_insights_test.dart` passes.

### Stage A — Foundation, Safety & Document Core (Phases 2 & 3 + Phase 11 Immediate Security Fixes)
1. **Security & Immutability Patch:**
   - Remove hardcoded `GROQ_API_KEY` from `apps/ai_server/core/config.py` (load via `.env`/env vars only; advise key rotation).
   - Add `Exports/` directory to `FilesystemService` and update `LocalPdfExportService` so exports write a new file in `Exports/` instead of overwriting `Original_PDFs/`.
   - Fix `annotationRepositoryProvider` to safely await `databaseProvider.future` (matching `documentRepositoryProvider`).
2. **Phase 2 — Additive SQLite `v5` Migration & Manifest:**
   - Implement pre-migration DB backup + transactional migration runner in `DatabaseService`.
   - Add tables: `subjects`, `units`, `topics`, `document_topics`, `document_chunks`, `document_index` (FTS5), `classification_results`, `document_versions`, `document_permissions`, `ingestion_jobs`, `knowledge_relationships`, `model_registry`, `ai_usage`, `action_logs`, `student_memory`.
   - Implement `StudyManifestService` (atomic temp-file + rename JSON export/import, SHA-256 content hashes, duplicate detection).
3. **Phase 3 — Controlled Document Library & Intelligence:**
   - Copy picked PDFs/TXT/DOCX/PPTX into app-private `Original_PDFs/`, compute SHA-256 hashes, preserve originals.
   - Build isolate-based chunked text/page extraction + SQLite FTS5 indexing + content-based classification with user review for low confidence.

### Stage B — Local Knowledge, Hybrid AI & Offline Queue (Phases 4, 5, 12)
4. **Phase 12 (Core Job Queue) & Phase 4 (RAG, Knowledge Graph, Syllabus):**
   - Persist extraction/indexing jobs in `ingestion_jobs` for crash/restart recovery.
   - Implement offline `LocalRagService` (FTS5 + page-cited context assembly + `My Materials` / `Learn More` / `Research` modes), `knowledge_relationships`, and `SyllabusService`.
   - Persist `apps/ai_server` FAISS indexes to disk (`FAISS_INDEX_PATH`) so server restarts do not lose indexed PDFs.
5. **Phase 5 — Hybrid AI Gateway:**
   - Wrap `AiGatewayService` inside `StudyAIGateway` + `StudyAIProvider` + `ModelRouter` with configurable endpoint, timeouts, retries, offline fallback, and explicit cloud-consent guardrails.

### Stage C — On-Device Model Runtime & Study Tutor (Phases 6 & 7)
6. **Phase 6 — Runtime Evaluation & Model Manager:**
   - Benchmark `llama.cpp` vs `LiteRT-LM` on target Android hardware (Qwen 2.5 0.5B, Gemma 3 1B, LFM2, FunctionGemma) before committing to one runtime.
   - Implement `ModelManagerService` with SHA-256 verification, atomic install, lifecycle memory unloading, and Benchmark Centre.
7. **Phase 7 — Local Study Tutor:**
   - Wire `GlobalAiChat` and `SeriousStudyScreen` to `StudyAIGateway`, supporting offline document-grounded Q&A, step-by-step explanations, summaries, and an automated educational evaluation suite.

### Stage D — Learning OS, Student Intelligence & Controlled Agent OS (Phases 8, 9, 10)
8. **Phase 8 — Learning OS:**
   - Add Exam Engine (2/5/10/16-mark answers with citations), Quiz Engine, Flashcards (spaced repetition), Revision Planner, and Concept Workspace without breaking existing `Tasks`, `Calendar`, `Notes`, `Focus`, `SeriousStudy`, or `Scribble`.
9. **Phase 9 — Student Intelligence OS:**
   - Extend `AnalyticsScreen` and `DashboardRepository` with topic mastery, mistake tracking, retention, syllabus coverage, and transparent uncertainty-aware Exam Readiness.
10. **Phase 10 — Agent OS & Controlled Automation:**
    - Implement `AgentPlanner`, typed `ToolRegistry`, `PermissionManager` (explicit approval for destructive/external ops), `ResultVerifier`, and `action_logs` audit trail.

### Stage E — Hardening, UI Polish & Release Validation (Phases 11, 13, 14, 15)
11. **Phase 11 & 13 — Full Privacy/Recovery & UI Integration:**
    - Wire `SettingsScreen` controls (profile, theme, encrypted backup/restore, cloud consent, permissions/privacy center, processing center, model manager).
12. **Phase 14 & 15 — Full Integration Scenarios A–G & Production Readiness:**
    - Run all 7 E2E scenarios, regression suite (including `FamilyInsights`), low-memory Android profiling, and produce `RELEASE_READINESS_REPORT.md`.

---

## 3. Items Requiring Explicit User Approval Before Phase 2

1. **Scope & Order:** Confirm proceeding with **Phase 2 (Foundation & Data Architecture)** using additive SQLite `v5` migrations + fixing the two critical preservation issues (`GROQ_API_KEY` removal from `config.py` and `LocalPdfExportService` non-destructive export to `Exports/`).
2. **Host Toolchain for Testing:** Confirm whether you want Flutter SDK + Android SDK installed on this Linux machine so we can run `flutter analyze`, `flutter test`, and Android builds natively as required by each phase checkpoint.
3. **Existing `apps/ai_server` Secret:** Confirm rotating the Groq API key currently exposed in `apps/ai_server/core/config.py`.
