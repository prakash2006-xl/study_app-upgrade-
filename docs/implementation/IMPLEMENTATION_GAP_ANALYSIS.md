# Implementation Gap Analysis — Study Mastery

**Date:** 2026-12-17  
**Reference:** Master Implementation, Upgrade & Quality Assurance Directive (Phases 0–16) & `CURRENT_ARCHITECTURE.md`

---

## Classification Legend

- **Already implemented** — Present and functional.
- **Partially implemented** — Core structure exists, requires additive extension.
- **Not implemented** — Absent from repository.
- **Needs improvement** — Exists with bugs, security risks, or incomplete wiring.
- **Blocked by a dependency** — Requires missing SDK/runtime/hardware benchmark.
- **Requires user approval** — Needs explicit user decision before modifying.

---

## 1. Blueprint Gap Analysis (Mapped to Master Directive Phases 1–16)

### Phase 1 — Foundation & Database Evolution
- **Existing SQLite v4 schema (18 tables):** **Already implemented** (`DatabaseService`, 5 repositories).
- **Missing schema entities (`subjects`, `units`, `topics`, `document_topics`, `document_chunks`, `document_index` FTS5, `embeddings`, `classification_results`, `document_versions`, `document_permissions`, `ingestion_jobs`, `knowledge_relationships`, `conversations`, `messages`, `quizzes`, `quiz_questions`, `quiz_attempts`, `flashcards`, `revision_plans`, `topic_mastery`, `student_memory`, `ai_usage`, `action_logs`, `model_registry`):** **Not implemented**.
- **Pre-migration DB backup, transactional `onUpgrade`, `PRAGMA foreign_keys = ON`, `annotationRepositoryProvider` async safety:** **Needs improvement**.

### Phase 2 — Local Metadata & Knowledge Manifest Engine
- **Metadata hierarchy (`Subject -> Unit -> Topic -> Subtopic -> Documents`) & topic association:** **Not implemented**.
- **Versioned atomic JSON Knowledge Manifest (`manifest.json`, schema v1, export/restore/validate/rebuild):** **Not implemented**.

### Phase 3 — Document Intelligence & Import Engine
- **Multi-file & folder import (Desktop + Android SAF) + app-private copying:** **Already implemented** (via recent `DocumentNotifierBatchImport` & `SafFolderImportHelper`).
- **Content SHA-256 hashing, duplicate detection, file validation, non-PDF extraction (DOCX/PPTX/TXT/OCR), chunking in batches, content-based classification & low-confidence user confirmation UI:** **Not implemented** (server has `PyPDFLoader` only; client only displays TXT/MD/images).

### Phase 4 — Complete Local RAG & Knowledge Retrieval Engine
- **Offline keyword retrieval (SQLite FTS5), metadata/topic-filtered retrieval, hybrid ranking, bounded context, page-level citation verification, prompt-injection isolation:** **Not implemented**.
- **Server-side FAISS RAG:** **Partially implemented** (`apps/ai_server/core/rag_engine.py`, RAM-only, no page citation enforcement).
- **Grounded answer modes (`My Materials`, `Learn More`, `Research`):** **Not implemented**.

### Phase 5 — Hybrid AI Gateway & Model Router
- **AI Gateway HTTP client (`AiGatewayService`):** **Partially implemented** (hardcoded `127.0.0.1:8000`, no model router, no `Offline First` / `Balanced` / `Advanced` modes, no consent gate).
- **Credential security:** **Needs improvement** (`GROQ_API_KEY` hardcoded in `apps/ai_server/core/config.py:13` — **Requires user approval** to rotate/remove default).

### Phase 6 — Local Model Runtime & Component Marketplace
- **Android runtime evaluation (`LiteRT-LM` vs `llama.cpp`) & 2–4 GB RAM benchmarking (Qwen, Gemma, LFM):** **Blocked by a dependency** (requires real Android device/emulator + NDK evaluation).
- **Model Marketplace (catalog, resumable download, SHA-256 verification, atomic install, lifecycle memory management, uninstall without deleting study data):** **Not implemented**.

### Phase 7 — Functional Local AI Study Tutor
- **Document Q&A & voice chat UI:** **Partially implemented** (`SeriousStudyScreen` drawer & `GlobalAiChat`, dependent on external server).
- **Offline tutoring (explanations, step-by-step math, summaries, comparisons, honest limitation notices):** **Not implemented**.

### Phase 8 — Learning OS Modules
- **Serious Study PDF workspace + 14 brushes/shapes + Scribble Canvas + Tasks + Calendar + Notes + Alarms + Focus Timer:** **Already implemented**.
- **AI Exam Engine (2/5/10/16-mark answers with citations), Quiz Engine (MCQ/short-answer/grading), Spaced-Repetition Flashcards, Revision Planner, Knowledge Workspace (concept maps/formula sheets):** **Not implemented**.

### Phase 9 — Student Intelligence OS
- **Study hours & task counts (`AnalyticsScreen`, `SummaryCardsRow`):** **Partially implemented** (`ClockCard` has a hardcoded `'3h 24m'` label).
- **Topic mastery, repeated mistakes, retention, syllabus coverage, data-grounded Exam Readiness:** **Not implemented**.

### Phase 10 — Knowledge Graph & Syllabus Intelligence
- **Prerequisite/Related/Part-of/Contrasts-with/Explained-by graph + Syllabus import & coverage tracking:** **Not implemented**.

### Phase 11 — Controlled In-App AI Automation
- **Typed Tool Registry, Permission Manager (routine vs approval-required), Result Verifier, `action_logs`:** **Not implemented**.

### Phase 12 — UI/UX Redesign & Navigation Quality
- **Existing responsive shell (`MainShell`) & dark theme (`AntigravityTheme`):** **Already implemented**.
- **UI/UX, dead-button, & responsive defects discovered in Phase 0:** **Needs improvement** (see Section 2).

### Phase 13–14 — Offline/Fallback/Recovery Engine & Security/Privacy
- **Persistent `ingestion_jobs` recovery, encrypted backup/restore, cloud consent controls, prompt-injection defense, `SettingsScreen` wiring:** **Not implemented / Needs improvement**.

### Phase 15–16 — Full Integration, Regression & Production Readiness
- **Pre-existing test fixes (`family_insights_test.dart`, `widget_test.dart`), E2E scenarios, Android AGP/JDK build alignment (`settings.gradle.kts` `9.1.0` -> `9.1.1` requires approval), release signing review:** **Blocked by a dependency / Requires user approval**.

---

## 2. UI/UX, Navigation & Fallback Defects Found in Phase 0

1. **`TopHeader` Overflow (`top_header.dart:17`):** Horizontal `Row` overflows at `<= 550px` width (`RenderFlex` overflow in `widget_test.dart`); bell button `onPressed: () {}` is a no-op with hardcoded `'3'` badge; greeting hardcodes `'Good Evening, Kavin 👋'`.
2. **Dead Dashboard Controls:** `TaskPanel` `'View all tasks'` (`task_panel.dart:175`), `SchedulePanel` `'View full calendar'` (`schedule_panel.dart:112`), `FocusTimer` skip (`focus_timer.dart:164`), and `PremiumSidebar` footer menu (`premium_sidebar.dart:164`) have empty `() {}` handlers.
3. **Hardcoded / Broken Dashboard Values:** `ClockCard` (`summary_cards.dart:200`) displays hardcoded `'Study Time Today 3h 24m'` instead of real study time; `RecentActivityPanel` (`recent_activity.dart:36,38`) outputs literal `\Xh ago` / `\Xm ago` due to escaped `\$`.
4. **Hardcoded Profile & Dead Settings (`settings_screen.dart` & `premium_sidebar.dart`):** Sidebar shows `'Kanav Arora'` while Settings/Header show `'Kavin'`; all switches and `'Sync Data'` / `'Export Data'` / `'Clear App Data'` / `'Edit Profile'` / `'Privacy Policy'` in `SettingsScreen` are `() {}` stubs.
5. **Serious Study & Global AI Stubs:** `SeriousStudyScreen` AppBar `Voice Note` button (`line 351`) is a no-op; `GlobalAiChat` without `documentId` returns a `"not yet implemented!"` stub; `SeriousStudyTile._pickFromDevice` passes raw path instead of `storedPath`.
6. **Router & Platform Fallbacks:** `GoRouter` (`app_router.dart`) lacks `errorBuilder` fallback for invalid routes; `MainShell._triggerAlarm` and `KeepFocusedWidget._loadLocalAudio` call `dart:io` `Directory` without `kIsWeb` guards.
7. **Pre-Existing Failing Tests:** `test/widget_test.dart` (stale library empty text + `pumpAndSettle` timeout on `ClockCard` timer) and `test/family_insights_test.dart` (shared `:memory:` DB `setUp()`).
