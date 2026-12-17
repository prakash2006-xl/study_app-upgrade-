# Current Architecture — Study Mastery (Personal Learning OS)

**Audit Date:** 2026-12-17  
**Repository Commit:** `95d7833` (+ user-requested pre-directive upgrades in working tree)  
**Source of Truth:** `apps/client/` (Flutter/Dart + Android Kotlin) and `apps/ai_server/` (Python FastAPI)

---

## 1. High-Level System Topology

```text
studyapp/
├── apps/
│   ├── client/                   # Flutter application (Android, Windows, Linux, macOS, Web, iOS)
│   │   ├── lib/
│   │   │   ├── main.dart         # Entry point: FilesystemService.initialize() + ProviderScope
│   │   │   ├── core/             # DB, filesystem, routing, theme, AI HTTP client, PDF export
│   │   │   ├── shared/drawing/   # Shared 14-brush engine, palettes & interactive Color Mixer
│   │   │   └── features/         # Feature-sliced UI + Riverpod providers + domain/data layers
│   │   ├── android/              # Kotlin Family Insights collectors + SafFolderImportHelper
│   │   └── test/                 # widget_test.dart, family_insights_test.dart, upgrades_test.dart
│   └── ai_server/                # Local/host Python FastAPI server (port 8000)
│       ├── main.py               # FastAPI app mounting /api/v1/ai
│       ├── api/routes.py         # index_document, ask_document, voice_chat, save_annotated_pdf, stubs
│       └── core/                 # Config, LangChain+FAISS+Groq RAG, Groq Whisper+gTTS voice, PyMuPDF annotator
└── docs/implementation/          # Audit, migration, baseline, status & QA documentation
```

---

## 2. Client Architecture (`apps/client`)

### 2.1 State Management & Dependency Injection
- **Framework:** `flutter_riverpod` (`^2.6.1`) wrapped in root `ProviderScope` (`apps/client/lib/main.dart`).
- **Providers:**
  - `FutureProvider<Database>` (`databaseProvider`)
  - `FutureProvider<Repository>` (`documentRepositoryProvider`, `taskRepositoryProvider`, `dashboardRepositoryProvider`)
  - `Provider<AnnotationRepository>` (`annotationRepositoryProvider` — reads `databaseProvider.value` synchronously)
  - `Provider<FamilyInsightsRepository?>` (`familyInsightsRepositoryProvider`)
  - `AsyncNotifierProvider` (`FolderNotifier`, `DocumentNotifier`, `TaskNotifier`, `AlarmNotifier`, `StudySessionNotifier`, `ScheduleItemNotifier`, `QuickNoteNotifier`, `ActivityLogNotifier`)
  - `AsyncNotifierProviderFamily` (`AnnotationNotifier` keyed by `documentId`)
  - `StateNotifierProvider` (`FamilyInsightsController`)
  - `StateProvider` (`currentFolderIdProvider`, `taskSortOrderProvider`, `familyInsightsRefreshTriggerProvider`)

### 2.2 Navigation & Routing (`apps/client/lib/core/routing/app_router.dart`)
- **Router:** `go_router` (`^17.5.0`) via `goRouterProvider`.
- **Shell:** `StatefulShellRoute.indexedStack` rendering `MainShell` (wide `>= 800px`: persistent `PremiumSidebar`; narrow `< 800px`: `AppBar` + `Drawer` + `GlobalAiChat` FAB + `_AlarmManagerWrapper` 15s timer):
  - Branch 0: `/` -> `DashboardScreen`
  - Branch 1: `/library` -> `LibraryScreen`
  - Branch 2: `/tasks` -> `TasksScreen`
  - Branch 3: `/calendar` -> `CalendarScreen`
  - Branch 4: `/notes` -> `NotesScreen`
  - Branch 5: `/alarms` -> `AlarmsScreen`
  - Branch 6: `/focus` -> `FocusScreen`
  - Branch 7: `/analytics` -> `AnalyticsScreen`
  - Branch 8: `/music` -> `MusicScreen`
  - Branch 9: `/settings` -> `SettingsScreen`
  - Branch 10: `/family_insights` -> `FamilyInsightsScreen`
- **Standalone pushed routes:**
  - `/serious_study` -> `SeriousStudyScreen` (`extra`: `filePath`, `documentId`)
  - `/scribble` -> `ScribbleScreen`

### 2.3 Persistence & Filesystem
- **SQLite Engine:** `DatabaseService`, schema **version 4** (`18` tables):
  - Web: `databaseFactoryFfiWeb` (`database.sqlite`)
  - Windows/Linux: `sqfliteFfiInit()` + `databaseFactoryFfi`
  - Android/iOS/macOS: standard `sqflite`
  - Native path: `<appDocDir>/LearningOS_Data/database.sqlite`
- **Managed Directories (`FilesystemService`):**
  - `LearningOS_Data/Original_PDFs`
  - `LearningOS_Data/Imported_Files`
  - `LearningOS_Data/Scribbles_Temp`
  - `LearningOS_Data/Voice_Notes`
  - `LearningOS_Data/Exports`
  - Plus `LearningOS_Data/spotify_session.json`, `custom_audio/`, `LearningOS_Scribbles/`, `LearningOS_Data/FamilyInsights_Exports/`.

---

## 3. Android Native Layer (`apps/client/android`)

- **Application ID / Namespace:** `com.example.personal_learning_os_client`
- **Gradle:** `compileSdk = flutter.compileSdkVersion`, `minSdk = flutter.minSdkVersion`, `targetSdk = flutter.targetSdkVersion`, Java/Kotlin JVM 17, `androidx.work:work-runtime-ktx:2.9.0`.
- **MethodChannels in `MainActivity.kt`:**
  1. `com.example.personal_learning_os_client/family_insights`: `FamilyUsageCollector`, `FamilyBatteryCollector`, `FamilyNetworkCollector`, `FamilyLocationCollector`, `FamilyNotificationListenerService`, `FamilyInsightsDataQueue`, `FamilyInsightsWorker`.
  2. `com.example.personal_learning_os_client/saf_import`: `SafFolderImportHelper` (`ACTION_OPEN_DOCUMENT_TREE` recursive copy into private staging).

---

## 4. AI Gateway Server (`apps/ai_server`)

- **Framework:** FastAPI + Uvicorn on `0.0.0.0:8000` (`AiGatewayService` client connects to `http://127.0.0.1:8000/api/v1/ai`).
- **Capabilities:** PDF indexing into in-memory FAISS (`all-MiniLM-L6-v2`) + Groq `llama-3.1-8b-instant` Q&A, Groq `whisper-large-v3` STT + `gTTS` TTS voice chat, PyMuPDF annotation burning, plus stub `/summarize` & `/speak` routes.
