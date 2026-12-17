# Implementation Gap Analysis — Study Mastery

**Date:** 2026-12-17  
**Baseline Commit:** `95d7833`  
**Reference:** Study Mastery Complete Implementation & Execution Master Plan v1.0 & `CURRENT_ARCHITECTURE.md`

---

## Classification Legend

- `ALREADY IMPLEMENTED` — Present and aligned with requirements.
- `PARTIALLY IMPLEMENTED` — Core capability exists, requires additive extension.
- `NOT IMPLEMENTED` — Not yet present in the codebase.
- `NEEDS IMPROVEMENT` — Exists but has a bug, security flaw, or preservation-rule violation.
- `BLOCKED BY DEPENDENCY` — Requires missing host SDK/dependency or prior phase.
- `REQUIRES USER APPROVAL` — Requires explicit user sign-off before execution.

---

## 1. Phase-by-Phase Requirement Mapping

### Phase 2 — Foundation & Data Architecture
| Requirement | Classification | Existing Related Code | Can Extend? | Dependencies | Complexity | Regression Risk | Smallest Safe Implementation |
|---|---|---|---|---|---|---|---|
| SQLite v4 schema preservation (`folders`, `documents`, `annotations`, `tasks`, dashboard + 9 Family Insights tables) | `ALREADY IMPLEMENTED` | `DatabaseService` (`database_service.dart`) | Yes | `sqflite` | Low | Low | Keep all 18 existing tables intact; add additive `v5+` migrations in `_upgradeSchema` inside `db.transaction()`. |
| Study/Knowledge tables (`subjects`, `units`, `topics`, `document_topics`, `document_chunks`, `document_index` FTS5, `classification_results`, `document_versions`, `document_permissions`, `ingestion_jobs`, `knowledge_relationships`, `model_registry`, `ai_usage`, `action_logs`, `student_memory`) | `NOT IMPLEMENTED` | `folders`, `documents`, `activity_logs` in `database_service.dart` | Yes (coexists with `folders`/`documents`) | `sqflite` FTS5 support verification on Android/FFI | High | Low (additive tables) | Add new tables incrementally in additive migrations; map `documents.folder_id` without dropping `folders`. Notice `activity_logs` already tracks UI activity — keep `activity_logs` for dashboard and add `action_logs` for Agent/Security audit. |
| Additive transactional migrations + pre-migration DB backup | `NEEDS IMPROVEMENT` | `DatabaseService._upgradeSchema` (`database_service.dart:303`) | Yes | `FilesystemService` | Medium | Medium | Wrap `_upgradeSchema` in transactions, copy `database.sqlite` to `LearningOS_Data/Backups/` before schema version bumps, and add `PRAGMA foreign_keys = ON`. |
| Versioned JSON metadata manifest (export/import, hashes, atomic write) | `NOT IMPLEMENTED` | `FamilyInsightsExportService` (pattern reference) | Yes (new service in `core/database/`) | `crypto` (SHA-256), `FilesystemService` | Medium | Low | Create `StudyManifestService` writing temp file -> `rename()` atomically into `LearningOS_Data/manifest.json`. |
| Data integrity (duplicate hash detection, interrupted-write recovery, consistency validation) | `NOT IMPLEMENTED` | `FilesystemService` | Yes | `crypto` | Medium | Low | Store `content_hash` on `documents`, check duplicates on import, validate manifest + DB references on startup. |

### Phase 3 — Document Library & Intelligence
| Requirement | Classification | Existing Related Code | Can Extend? | Dependencies | Complexity | Regression Risk | Smallest Safe Implementation |
|---|---|---|---|---|---|---|---|
| PDF import via `FilePicker` / Android SAF | `PARTIALLY IMPLEMENTED` | `LibraryScreen._importPdf`, `DocumentNotifier.importDocument` | Yes | `file_picker` | Low | Low | Keep `FilePicker` entrypoint; copy picked file into `FilesystemService.originalPdfsPath` with UUID + SHA-256 before inserting into `documents`. |
| Multi-format support (DOCX, PPTX, TXT, image OCR) | `NOT IMPLEMENTED` | `LibraryScreen._importPdf` (`allowedExtensions: ['pdf']`) | Yes | Pure Dart / Android ML Kit or Python extractors (needs decision/eval) | High | Low | Introduce `DocumentExtractor` interface with PDF (`syncfusion_flutter_pdf`/PyMuPDF) + TXT first, then DOCX/PPTX/OCR adapters. |
| Immutable originals & safe PDF export | `NEEDS IMPROVEMENT` | `LocalPdfExportService.burnAnnotationsToPdf`, `AiGatewayService.exportAnnotatedPdf` | Yes | `syncfusion_flutter_pdf`, `FilesystemService` | Medium | Medium (Serious Study export flow) | **Fix in-place overwrite:** add `Exports/` in `FilesystemService` and write annotated copies to `Exports/` rather than overwriting `Original_PDFs/`. |
| Extraction (text, headings, tables, page/slide numbers, batch/streaming) | `NOT IMPLEMENTED` | `apps/ai_server/core/rag_engine.py` (`PyPDFLoader` server-side only) | Yes | Local Dart/Android extractor + isolate batching | High | Low | Create on-device chunked page extractor running in a Dart `Isolate` so large PDFs do not OOM or block UI. |
| Content-based classification (Subject/Unit/Topic/Keywords, multi-topic, confidence confirmation) | `NOT IMPLEMENTED` | `Folder` / `folders` table | Yes | Extraction + local classifier/LLM | Medium | Low | Add `ClassificationService` + review prompt UI when confidence < threshold. |
| Offline search & retrieval (SQLite FTS5 + metadata filter + page-aware chunks) | `NOT IMPLEMENTED` | None (current search/RAG is server-only in-memory FAISS) | Yes | SQLite FTS5 | Medium | Low | Create `document_chunks` + `document_index` (`FTS5`) repository for instant offline page-cited search. |

### Phase 4 — Local Knowledge & RAG Engine
| Requirement | Classification | Existing Related Code | Can Extend? | Dependencies | Complexity | Regression Risk | Smallest Safe Implementation |
|---|---|---|---|---|---|---|---|
| Offline-first retrieval pipeline (question analysis -> FTS5/semantic -> citation-validated context) | `PARTIALLY IMPLEMENTED` | `apps/ai_server/core/rag_engine.py` (server-only, no page citation enforcement, in-memory FAISS lost on restart) | Yes (add local Dart RAG service + persist server FAISS) | Phase 3 chunks + FTS5 | High | Low | Build `LocalRagService` in Dart backed by SQLite FTS5 + chunk citations; keep `ai_server` RAG as optional remote/desktop accelerator and persist its FAISS index to `FAISS_INDEX_PATH`. |
| Answering modes (`My Materials`, `Learn More`, `Research`) | `NOT IMPLEMENTED` | `RagEngine.prompt` (hardcoded single prompt) | Yes | AI Gateway + prompt templates | Medium | Low | Parameterize prompt & source policy by `AnswerMode` enum. |
| Concept knowledge graph (`Prerequisite`, `Related`, `Part of`, `Contrasts with`, `Explained by`) | `NOT IMPLEMENTED` | None | Yes | `knowledge_relationships` table | Medium | Low | Add repository + graph edge queries linked to `topics`. |
| Syllabus import & coverage mapping (`Covered`, `Partially covered`, `Missing`, `Insufficient`) | `NOT IMPLEMENTED` | None | Yes | `subjects`, `units`, `topics`, `documents` | Medium | Low | Parse syllabus text/outline into `units`/`topics` and compute coverage from mapped `document_topics`. |

### Phase 5 — Hybrid AI Gateway
| Requirement | Classification | Existing Related Code | Can Extend? | Dependencies | Complexity | Regression Risk | Smallest Safe Implementation |
|---|---|---|---|---|---|---|---|
| Unified `StudyAIProvider` + `AiGateway` + `ModelRouter` | `PARTIALLY IMPLEMENTED` | `AiGatewayService` (`ai_gateway_service.dart` hardcoded to `http://127.0.0.1:8000`) | Yes | Local provider (Phase 6) + existing FastAPI server | High | Medium (`GlobalAiChat`, `SeriousStudyScreen`) | Keep `AiGatewayService` public methods intact as adapters delegating to a new `StudyAIGateway` + `StudyAIProvider` interface + `ModelRouter`. |
| Cloud integration security (no hardcoded keys, configurable endpoint, timeouts, retries, streaming, cancellation) | `NEEDS IMPROVEMENT` | `apps/ai_server/core/config.py` (hardcoded `GROQ_API_KEY`), `ai_gateway_service.dart` (no timeouts/cancel/endpoint config) | Yes | Secure storage / `.env` | Medium | Low | Remove hardcoded key from `config.py`; add configurable server URL in `Settings`, HTTP timeouts, and graceful offline error handling. |

### Phase 6 — Local AI Model Runtime & Download Manager
| Requirement | Classification | Existing Related Code | Can Extend? | Dependencies | Complexity | Regression Risk | Smallest Safe Implementation |
|---|---|---|---|---|---|---|---|
| Runtime evaluation (`llama.cpp` vs `LiteRT-LM`) & candidate benchmarking (Qwen 2.5 0.5B, Gemma 3 1B, LFM2, FunctionGemma) | `BLOCKED BY DEPENDENCY` | None | N/A | Android NDK / Flutter FFI / real Android device testing | High | Low | Evaluate FFI/platform-channel `llama.cpp` vs `LiteRT-LM` once Flutter + Android SDK/NDK are available; **do not commit to runtime before device RAM/speed testing**. |
| Model marketplace, SHA-256 verified downloads, resume, lifecycle memory unloading, Benchmark Centre | `NOT IMPLEMENTED` | None | Yes (new feature module `features/models/`) | `model_registry` table, HTTP range/stream download, `crypto` | High | Low | Implement `ModelManagerService` + `model_registry` table + `ModelRuntimeAdapter` before wiring real GGUF/TFLite runtime. |

### Phase 7 — Local Study Tutor
| Requirement | Classification | Existing Related Code | Can Extend? | Dependencies | Complexity | Regression Risk | Smallest Safe Implementation |
|---|---|---|---|---|---|---|---|
| Offline tutor modes (explanations, doc-grounded Q&A, step-by-step math, summaries, comparisons, quiz/flashcard gen) + evaluation dataset | `NOT IMPLEMENTED` | `SeriousStudyScreen` AI drawer, `GlobalAiChat` (currently stubbed when `documentId == null`) | Yes | Phases 4, 5, 6 | High | Low | Route `GlobalAiChat` and `SeriousStudyScreen` through `StudyAIGateway` with explicit offline fallback and honest capability notices. |

### Phase 8 — Learning OS
| Requirement | Classification | Existing Related Code | Can Extend? | Dependencies | Complexity | Regression Risk | Smallest Safe Implementation |
|---|---|---|---|---|---|---|---|
| AI Tutor, Exam Engine (2/5/10/16-mark), Quiz Engine, Flashcards (SRS), Revision Planner, Interactive Workspace | `PARTIALLY IMPLEMENTED` | `TasksScreen`, `CalendarScreen`, `NotesScreen`, `FocusScreen`, `SeriousStudyScreen`, `ScribbleScreen` | Yes | Phases 2–7 | High | Low | Keep existing Tasks, Calendar, Notes, Focus, SeriousStudy, Scribble screens working; add Quiz, Flashcards, Exam Engine, Revision Planner, and Concept Workspace as additive modules/tabs. |

### Phase 9 — Student Intelligence OS
| Requirement | Classification | Existing Related Code | Can Extend? | Dependencies | Complexity | Regression Risk | Smallest Safe Implementation |
|---|---|---|---|---|---|---|---|
| Topic mastery, repeated mistake detection, quiz accuracy, retention, syllabus coverage, data-grounded Exam Readiness | `PARTIALLY IMPLEMENTED` | `AnalyticsScreen`, `StudySession`, `TaskNotifier` | Yes | Phases 4, 8 | Medium-High | Low | Extend `AnalyticsScreen` / `DashboardRepository` with deterministic mastery & readiness calculations derived strictly from SQLite records. |

### Phase 10 — Agent OS & Controlled Automation
| Requirement | Classification | Existing Related Code | Can Extend? | Dependencies | Complexity | Regression Risk | Smallest Safe Implementation |
|---|---|---|---|---|---|---|---|
| Agent planner, tool registry, permission manager, action executor, result verifier, `action_logs` | `NOT IMPLEMENTED` | `ActivityLog` (UI log only) | Yes | Phases 5, 8, 11 | High | Low | Build typed `ToolRegistry` + `PermissionPolicy` (`auto` vs `requiresApproval` dialog) + `action_logs` table; zero raw SQL or shell tools. |

### Phase 11 — Security, Privacy & Recovery
| Requirement | Classification | Existing Related Code | Can Extend? | Dependencies | Complexity | Regression Risk | Smallest Safe Implementation |
|---|---|---|---|---|---|---|---|
| Document-level access control, app-private storage, prompt-injection defense, cloud consent, encrypted backup/restore, DB recovery | `NEEDS IMPROVEMENT` | `FamilyInsights` privacy model (good pattern), `config.py` (exposed key), `SettingsScreen` (stubbed export/clear) | Yes | `flutter_secure_storage` or Android Keystore channel | High | Medium | Fix `config.py` secret exposure immediately in Phase 2/5, isolate document text as untrusted data in prompts, wire `SettingsScreen` backup/restore and cloud consent toggles. |

### Phase 12 — Offline Queue & Synchronisation
| Requirement | Classification | Existing Related Code | Can Extend? | Dependencies | Complexity | Regression Risk | Smallest Safe Implementation |
|---|---|---|---|---|---|---|---|
| Persistent resumable `ingestion_jobs` queue + retry + optional encrypted sync | `NOT IMPLEMENTED` | `FamilyInsightsDataQueue` (Android pattern for monitoring) | Yes | `ingestion_jobs` table (Phase 2) | Medium | Low | Persist indexing/extraction job states (`pending`, `running`, `failed`, `completed`) in SQLite and resume on app startup. |

### Phase 13 — UI/UX Integration
| Requirement | Classification | Existing Related Code | Can Extend? | Dependencies | Complexity | Regression Risk | Smallest Safe Implementation |
|---|---|---|---|---|---|---|---|
| Integrate Library, Tutor, Model Manager, Processing Centre, Syllabus, Quiz/Flashcards, Revision Planner, Progress, AI Settings, Permissions/Privacy | `PARTIALLY IMPLEMENTED` | `MainShell`, `PremiumSidebar`, `SettingsScreen` (stubs), `LibraryScreen`, `AnalyticsScreen` | Yes | Phases 3–12 | Medium-High | Medium (navigation & responsive overflows) | Preserve existing 11 sidebar items + `SeriousStudy`/`Scribble` routes; expose new centers cleanly via `Settings`, `Library` sub-views, or approved navigation additions. |

### Phase 14 & 15 — Integration Testing & Production Readiness
| Requirement | Classification | Existing Related Code | Can Extend? | Dependencies | Complexity | Regression Risk | Smallest Safe Implementation |
|---|---|---|---|---|---|---|---|
| E2E scenarios A–G, regression suite, release signing/config, `RELEASE_READINESS_REPORT.md` | `BLOCKED BY DEPENDENCY` | `test/widget_test.dart` (stale), `test/family_insights_test.dart` | Yes | Flutter SDK + Android SDK + Phases 2–13 | High | Low | Fix `widget_test.dart` & `family_insights_test.dart` `setUp()` once Flutter SDK is installed, then add scenario integration tests per phase. |

---

## 2. Dependency Graph

```text
[Host Toolchain: Flutter SDK + Android SDK + Python venv]  <-- Needed for build/test verification
                    │
                    ▼
[Phase 2: SQLite v5+ Migrations, Backups, JSON Manifest, Secret Cleanup]
          │                                       │
          ▼                                       ▼
[Phase 3: Private Storage, Extractors, FTS5]    [Phase 12: Persistent Offline Job Queue]
          │                                       │
          └───────────────┬───────────────────────┘
                          ▼
            [Phase 4: Local Knowledge, RAG, Knowledge Graph, Syllabus]
                          │
                          ▼
            [Phase 5: Hybrid AI Gateway & Router] ◄─── [Phase 11: Security, Privacy & Recovery]
                          │
                          ▼
            [Phase 6: Local Model Runtime & Download Manager]  <-- Needs Android NDK/Device eval
                          │
                          ▼
            [Phase 7: Local Study Tutor & Evaluation Benchmark]
                          │
                          ▼
            [Phase 8: Learning OS (Exam, Quiz, Flashcards, Planner, Workspace)]
                          │
                          ▼
            [Phase 9: Student Intelligence OS (Mastery & Readiness)]
                          │
                          ▼
            [Phase 10: Agent OS & Controlled Automation]
                          │
                          ▼
            [Phase 13: UI/UX Integration] ──► [Phase 14: E2E & Regression] ──► [Phase 15: Production Readiness]
```
