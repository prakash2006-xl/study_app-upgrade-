# Release Readiness Report — Study Mastery

**Last Updated:** 2026-12-17  
**Current Phase:** Phase 0 — Repository Audit & Preservation Baseline  
**Release Recommendation:** **NOT READY FOR PRODUCTION** (Audit & baseline phase only; Phases 1–16 pending)

---

## 1. Current State Summary

### Implemented Features (Verified in Code)
- **App Shell & Navigation:** Responsive `MainShell` (`PremiumSidebar` + Drawer + `GlobalAiChat` FAB + `_AlarmManagerWrapper`), 11 `StatefulShellBranch` tabs, `/serious_study`, `/scribble`.
- **Dashboard & Productivity:** `Tasks`, `Calendar`, `Notes`, `Alarms`, `Focus Timer`, `Analytics`, `Music Player` (Lo-Fi Radio, multi-file Local Library, Spotify OAuth PKCE/Connect/Preview).
- **Document Study & Drawing:** `LibraryScreen` (multi-file & recursive folder import + Android SAF tree helper, private storage copying), `SeriousStudyScreen` (`pdfx` viewer + 14 brushes + shapes + sticky notes/bookmarks + undo/redo + non-destructive PDF export to `Exports/`), `ScribbleScreen` (14 brushes + shapes + paper modes + Color Mixer + PNG export).
- **Family Insights:** Native Android Kotlin collectors (`UsageStatsManager`, `NotificationListenerService`, `BatteryManager`, `NetworkStatsManager`, opt-in `LocationManager`, `WorkManager`), SQLite v4 persistence, JSON/CSV export.

### Partially Implemented / Prototype Features
- **AI Backend (`apps/ai_server`):** In-memory-only FAISS RAG via Groq `llama-3.1-8b-instant` and voice chat via Groq `whisper-large-v3` + `gTTS`; `/summarize` and `/speak` are stubs; `config.py` has an exposed `GROQ_API_KEY`.
- **Settings Screen:** Family Insights link works; Dark Mode/Notifications/Sound/Profile/Sync/Export/Clear are non-functional UI stubs.
- **Global AI Chat:** Works only when passed a `documentId`; global FAB returns a static placeholder message.

### Not Implemented (Planned in Phases 1–16)
- Metadata hierarchy (`subjects`, `units`, `topics`, `document_topics`, `document_chunks`, `FTS5`, `knowledge_relationships`, `student_memory`, `model_registry`, `ai_usage`, `action_logs`).
- Versioned JSON Knowledge Manifest (`manifest.json`).
- Multi-format text/structure extraction (DOCX/PPTX/OCR) & content-based classification.
- Local offline RAG engine, answering modes (`My Materials`, `Learn More`, `Research`), Knowledge Graph, Syllabus mapping.
- Hybrid AI Gateway, Model Router, on-device LLM runtime (`llama.cpp` / `LiteRT-LM`) & Component Marketplace.
- Local Study Tutor, Exam Engine, Quiz Engine, Spaced-Repetition Flashcards, Revision Planner, Student Intelligence OS, Controlled AI Automation, Offline Job Queue, UI/UX overhaul.

---

## 2. Current Blockers & Known Risks

1. **Android Build Blocker:** `android/settings.gradle.kts` uses AGP `9.1.0` (Flutter `3.50.3` requires `>= 9.1.1`) and OpenJDK 27 `jlink` fails in `:jni:androidJdkImage` (Temurin JDK 21 setup in progress).
2. **Hardcoded API Key (`CRITICAL`):** `apps/ai_server/core/config.py:13` contains a hardcoded `GROQ_API_KEY`.
3. **Pre-Existing Failing Tests:** `test/family_insights_test.dart` (10 SQLite tests) and `test/widget_test.dart` (1 test) fail in the baseline suite (`+11 -11`).
4. **Release Signing:** `apps/client/android/app/build.gradle.kts` uses `debug` signing config for `release` builds.
5. **UI/Navigation Defects:** Dead buttons on Dashboard (`View all tasks`, `View full calendar`, notification bell, timer skip) and `SettingsScreen` stubs, `TopHeader` overflow on narrow screens, and `\Xh ago` string escape bug in `RecentActivityPanel`.
