# Current Architecture — Study Mastery (Personal Learning OS)

**Audit Date:** 2026-12-17  
**Repository Commit:** `95d7833` (`main`)  
**Source of Truth:** `apps/client/` (Flutter/Dart + Android Kotlin) and `apps/ai_server/` (Python FastAPI)

---

## 1. High-Level System Topology

The repository is structured as a two-app monorepo:

```text
studyapp/
├── apps/
│   ├── client/                   # Flutter application (Android, Windows, Linux, macOS, Web, iOS)
│   │   ├── lib/
│   │   │   ├── main.dart         # Entry point: FilesystemService.initialize() + ProviderScope
│   │   │   ├── core/             # Shared DB, filesystem, routing, theme, AI HTTP client, PDF export
│   │   │   └── features/         # Feature-sliced UI + Riverpod providers + domain/data layers
│   │   ├── android/              # Native Kotlin collectors, WorkManager, NotificationListenerService
│   │   └── test/                 # Widget and SQLite/service tests
│   └── ai_server/                # Local/host Python FastAPI server (port 8000)
│       ├── main.py               # FastAPI app mounting /api/v1/ai
│       ├── api/routes.py         # Endpoints: index_document, ask_document, voice_chat, save_annotated_pdf, stubs
│       └── core/                 # Config, LangChain+FAISS+Groq RAG, Groq Whisper+gTTS voice, PyMuPDF annotator
├── HOW_TO_RUN_APP.md
├── README_ANTIGRAVITY_PERSONAL_LEARNING_OS.md
└── Personal_Learning_OS_Master_Architecture_v3_Antigravity.pdf
```

---

## 2. Client Architecture (`apps/client`)

### 2.1 State Management & Dependency Injection
- **Framework:** `flutter_riverpod` (`^2.6.1`) wrapped in root `ProviderScope` (`apps/client/lib/main.dart`).
- **Provider patterns used:**
  - `FutureProvider<Database>` (`databaseProvider`)
  - `FutureProvider<Repository>` (`documentRepositoryProvider`, `taskRepositoryProvider`, `dashboardRepositoryProvider`)
  - `Provider<AnnotationRepository>` (`annotationRepositoryProvider`, synchronous read of `databaseProvider.value`)
  - `Provider<FamilyInsightsRepository?>` (`familyInsightsRepositoryProvider`)
  - `AsyncNotifierProvider` (`FolderNotifier`, `DocumentNotifier`, `TaskNotifier`, `AlarmNotifier`, `StudySessionNotifier`, `ScheduleItemNotifier`, `QuickNoteNotifier`, `ActivityLogNotifier`)
  - `AsyncNotifierProviderFamily` (`AnnotationNotifier` keyed by `documentId`)
  - `StateNotifierProvider` (`FamilyInsightsController`)
  - `StateProvider` (`currentFolderIdProvider`, `taskSortOrderProvider`, `familyInsightsRefreshTriggerProvider`)

### 2.2 Navigation & Routing (`apps/client/lib/core/routing/app_router.dart`)
- **Router:** `go_router` (`^17.5.0`) via `goRouterProvider`.
- **Shell:** `StatefulShellRoute.indexedStack` rendering `MainShell` (wide `>= 800px`: persistent `PremiumSidebar` + content; narrow `< 800px`: `AppBar` + `Drawer` + `GlobalAiChat` FAB + `_AlarmManagerWrapper` 15s polling timer):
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
- **Standalone routes:**
  - `/serious_study` -> `SeriousStudyScreen` (`extra`: `filePath`, `documentId`)
  - `/scribble` -> `ScribbleScreen`

### 2.3 Persistence & Filesystem
- **SQLite Engine:** `DatabaseService` (`apps/client/lib/core/database/database_service.dart`), schema **version 4**:
  - Web: `databaseFactoryFfiWeb` (`database.sqlite`)
  - Windows/Linux: `sqfliteFfiInit()` + `databaseFactoryFfi`
  - Android/iOS/macOS: standard `sqflite` `openDatabase`
  - File path (native): `<appDocDir>/LearningOS_Data/database.sqlite`
- **Managed Directories (`FilesystemService`):**
  - `<appDocDir>/LearningOS_Data/Original_PDFs`
  - `<appDocDir>/LearningOS_Data/Scribbles_Temp`
  - `<appDocDir>/LearningOS_Data/Voice_Notes`
  - Additional directories created directly in features/services:
    - `<appDocDir>/custom_audio` (`MusicScreen`, `MainShell`)
    - `<appDocDir>/LearningOS_Scribbles` (`AiGatewayService.exportAnnotatedPdf`)
    - `<appDocDir>/LearningOS_Data/FamilyInsights_Exports` (`FamilyInsightsExportService`)
    - `<appDocDir>/Scribble_<timestamp>.png` (`ScribbleScreen`)

### 2.4 Database Schema Audit (SQLite v4 — 18 Tables)

| Table | Primary Key | Foreign Keys / Constraints | Indexes | Owner Module |
|---|---|---|---|---|
| `folders` | `id TEXT` | `parent_id TEXT` (logical, no FK constraint) | Implicit PK | `DocumentRepository` |
| `documents` | `id TEXT` | `folder_id TEXT` (logical, no FK constraint) | Implicit PK | `DocumentRepository` |
| `annotations` | `id TEXT` | `FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE` | Implicit PK | `AnnotationRepository` |
| `tasks` | `id TEXT` | None (v3 added `category`, `priority`) | Implicit PK | `TaskRepository` |
| `alarms` | `id TEXT` | None | Implicit PK | `DashboardRepository` |
| `study_sessions` | `id TEXT` | None | Implicit PK | `DashboardRepository` |
| `schedule_items` | `id TEXT` | None | Implicit PK | `DashboardRepository` |
| `quick_notes` | `id TEXT` | None | Implicit PK | `DashboardRepository` |
| `activity_logs` | `id TEXT` | None | Implicit PK | `DashboardRepository` |
| `device_activity` | `id TEXT` | `UNIQUE(device_id)` | Implicit PK/Unique | `FamilyInsightsRepository` |
| `app_usage_events` | `id TEXT` | `UNIQUE(device_id, package_name, timestamp, event_type) ON CONFLICT IGNORE` | `idx_app_usage_events_ts`, `_pkg`, `_dev` | `FamilyInsightsRepository` |
| `screen_activity` | `id TEXT` | `UNIQUE(device_id, timestamp, event_type) ON CONFLICT IGNORE` | `idx_screen_activity_ts`, `_dev` | `FamilyInsightsRepository` |
| `notification_metadata` | `id TEXT` | `UNIQUE(device_id, package_name, timestamp) ON CONFLICT IGNORE` | `idx_notification_metadata_ts`, `_pkg`, `_dev` | `FamilyInsightsRepository` |
| `battery_history` | `id TEXT` | `UNIQUE(device_id, timestamp) ON CONFLICT IGNORE` | `idx_battery_history_ts`, `_dev` | `FamilyInsightsRepository` |
| `network_usage` | `id TEXT` | `UNIQUE(device_id, network_type, package_name, start_time, end_time) ON CONFLICT IGNORE` | `idx_network_usage_ts`, `_dev`, `_pkg` | `FamilyInsightsRepository` |
| `location_history` | `id TEXT` | `UNIQUE(device_id, timestamp) ON CONFLICT IGNORE` | `idx_location_history_ts`, `_dev` | `FamilyInsightsRepository` |
| `daily_activity_reports` | `id TEXT` | `UNIQUE(device_id, date) ON CONFLICT REPLACE` | `idx_daily_activity_reports_date`, `_dev` | `FamilyInsightsRepository` |
| `monitoring_permissions` | `id TEXT` | `UNIQUE(permission_key)` | `idx_monitoring_permissions_key` | `FamilyInsightsRepository` |

**Migration History:**
- `v1 -> v2`: `CREATE TABLE IF NOT EXISTS folders`, `ALTER TABLE documents ADD COLUMN folder_id TEXT`.
- `v2 -> v3`: `ALTER TABLE tasks ADD COLUMN category`, `priority`; created `alarms`, `study_sessions`, `schedule_items`, `quick_notes`, `activity_logs`.
- `v3 -> v4`: Created all 9 `family_insights` tables + indexes via `_createFamilyInsightsTables`.

---

## 3. Android Native Layer (`apps/client/android`)

- **Package / Application ID:** `com.example.personal_learning_os_client`
- **Gradle config:** `compileSdk = flutter.compileSdkVersion`, `minSdk = flutter.minSdkVersion`, `targetSdk = flutter.targetSdkVersion`, Java/Kotlin JVM target 17, `androidx.work:work-runtime-ktx:2.9.0`.
- **MethodChannel:** `com.example.personal_learning_os_client/family_insights` in `MainActivity.kt`.
- **Native Components:**
  - `FamilyUsageCollector.kt` (`UsageStatsManager`, screen events, foreground app summaries)
  - `FamilyBatteryCollector.kt` (`BatteryManager` snapshot)
  - `FamilyNetworkCollector.kt` (`NetworkStatsManager` Wi-Fi / Mobile usage)
  - `FamilyLocationCollector.kt` (opt-in `LocationManager` snapshot)
  - `FamilyNotificationListenerService.kt` (`NotificationListenerService` storing package, category, timestamp only)
  - `FamilyInsightsDataQueue.kt` (`SharedPreferences` `"family_insights_queue"` thread-safe queue)
  - `FamilyInsightsWorker.kt` (`CoroutineWorker` scheduled periodically via `WorkManager`, min 15m, battery-not-low constraint)

---

## 4. AI Gateway Server (`apps/ai_server`)

- **Framework:** FastAPI + Uvicorn on `0.0.0.0:8000` (`AiGatewayService` client connects to `http://127.0.0.1:8000/api/v1/ai`).
- **Endpoints (`apps/ai_server/api/routes.py`):**
  - `GET /` — health/welcome message
  - `POST /api/v1/ai/index_document` — receives PDF upload, loads via `PyPDFLoader`, splits via `RecursiveCharacterTextSplitter(1000, 200)`, embeds with `HuggingFaceEmbeddings("all-MiniLM-L6-v2")`, stores FAISS index in **in-memory** `_vectorstores[document_id]`
  - `POST /api/v1/ai/ask_document` — retrieves top `k=4` chunks from `_vectorstores[document_id]` and queries `ChatGroq(model_name="llama-3.1-8b-instant")`
  - `POST /api/v1/ai/voice_chat` — transcribes incoming audio via Groq `whisper-large-v3`, calls `rag_engine.ask_question`, generates MP3 via `gTTS`
  - `POST /api/v1/ai/save_annotated_pdf` — burns Flutter stroke/shape JSON onto PDF pages via PyMuPDF (`fitz`)
  - `POST /api/v1/ai/summarize` — **stub** returning static text
  - `POST /api/v1/ai/speak` — **stub** returning static path `/static/audio_sample.mp3`
