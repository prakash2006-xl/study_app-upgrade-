# Preservation Baseline — Study Mastery

**Recorded:** 2026-12-17T19:00:00+05:30  
**Execution Status:** Phase 0 Baseline Recorded (Flutter/Android runtime execution blocked by missing SDKs on host)

---

## 1. Git & Rollback Checkpoint

- **Repository Path:** `/home/prakash/main/studyapp`
- **Current Branch:** `main`
- **Tracking Remote:** `origin` -> `https://github.com/prakash2006-xl/study_app-upgrade-.git` (original `study_mastery.git` detached cleanly as requested)
- **Baseline Commit:** `95d7833476b3cb8aa2426b4a0e932dc3cfea6667` (`feat: implement family insights feature with android monitoring services and flutter ui`)
- **Pre-Phase-0 Working Tree:** Clean (`nothing to commit, working tree clean`)
- **Rollback Strategy:** All upgrades must preserve `95d7833` cleanly in Git history without force-pushing, rewriting history, or destructive database drops. Database upgrades (`v4 -> v5+`) must be additive and preceded by a file copy backup of `<appDocDir>/LearningOS_Data/database.sqlite`.

---

## 2. Environment & Toolchain Status

| Tool / SDK | Status on Host (Fedora 45 x86_64) | Notes |
|---|---|---|
| `git` | Installed (`2.56.1`) | Global identity configured (`prakash` / `rskakavin@gmail.com`) |
| `flutter` / `dart` | Installed (`Flutter 3.50.3` / `Dart 3.14.3`) | Installed at `/home/prakash/.local/opt/flutter` and linked in `~/.local/bin` |
| `java` / `javac` | Installed (`OpenJDK 27.0.1.1`) | Full JDK at `/usr/lib/jvm/java-latest-openjdk` (`flutter config --jdk-dir` & `JAVA_HOME` configured; `/usr/lib/jvm/java-25-openjdk` is JRE-only) |
| `gradle` | Installed (`9.3.1`) | Installed at `/home/prakash/.local/opt/gradle-9.3.1` and linked in `~/.local/bin` |
| Android SDK / `sdkmanager` / `adb` | Installed (`Platform 36`, `Platform 37.0`, `Build-Tools 36.0.0`, `37.0.0`, `NDK 28.2.13676358`, `adb 37.0.3`, `Android CLI 1.1.17205650`) | Installed at `/home/prakash/Android/Sdk`; licenses accepted; `flutter doctor` Android toolchain check `[✓]` |
| `python3` | Installed (`3.15.2`) | `pip 26.1.2` and `uv 0.13.17` installed in `~/.local/bin` |
| AI Server Python deps | **NOT INSTALLED** | `fastapi`, `uvicorn`, `pydantic`, `pydantic_settings`, `faiss`, `numpy`, `fitz`, `groq`, `gtts`, `langchain_community`, `langchain_groq` all returned `NOT INSTALLED` |

---

## 3. Baseline Build & Test Results

| Check | Command | Result | Details |
|---|---|---|---|
| Python syntax check | `python3 -m py_compile apps/ai_server/main.py apps/ai_server/api/routes.py apps/ai_server/core/*.py` | **PASSED** (`py_compile OK`) | Syntax valid across all 6 Python server files (`__pycache__` cleaned afterward) |
| Flutter static analysis | `flutter analyze` | **0 errors** (exit 1 due to lints/warnings) | `157 issues found` (warnings & deprecation/lint infos; 0 `error •` diagnostics) |
| Flutter unit/widget tests | `flutter test` | **FAILED (`+3 -11`)** | 3 JSON/CSV export tests passed; 10 SQLite/service tests in `test/family_insights_test.dart` failed due to shared `:memory:` DB `setUp()` bug; `test/widget_test.dart` failed with `TopHeader` `RenderFlex` overflow at 502px width and `pumpAndSettle` timeout |
| Android debug APK build | `flutter build apk --debug` | **FAILED (AGP check)** | Failed because project `android/settings.gradle.kts` specifies AGP `9.1.0` while Flutter 3.50.3 requires `>= 9.1.1`. Re-running with `--android-skip-build-dependency-validation` uncovered `java-25-openjdk` missing `javac`; retry with `JAVA_HOME=/usr/lib/jvm/java-latest-openjdk` was canceled before completion |
| AI Server startup | `python3 apps/ai_server/main.py` | **NOT RUN (BLOCKED)** | Python packages in `requirements.txt` not installed |

### Pre-Existing Test & Build Issues Identified by Static Audit
1. **`apps/client/test/widget_test.dart`:**
   - Line 64 asserts `find.text('No documents in your library.')`, whereas `LibraryScreen` (`apps/client/lib/features/library/presentation/library_screen.dart:133`) displays `'No documents or folders here.'`.
   - `MockTaskNotifier` / `MockDocumentNotifier` implement `AsyncNotifier` directly without overriding all methods/getters or `TaskNotifier` private/inherited behavior cleanly — needs verification once `flutter test` is runnable.
2. **`apps/client/test/family_insights_test.dart`:**
   - Top-level `setUp()` (lines 165–179) opens an unused `inMemoryDatabasePath` without running `DatabaseService.createSchemaForTesting`; individual test groups initialize their own inline databases instead (and lines 172/177 reference `DatabaseService.database` without awaiting or closing properly).
3. **`apps/ai_server/requirements.txt` vs Imports:**
   - Missing explicit entries for `pydantic-settings`, `langchain-community`, `langchain-text-splitters`, `langchain-groq`, `langchain-core`, `groq`, `gTTS`, `pypdf`, `sentence-transformers` imported across `config.py`, `rag_engine.py`, and `voice_engine.py`.

---

## 4. Database & Storage Baseline

- **SQLite Version:** `4`
- **Database File:** `<appDocDir>/LearningOS_Data/database.sqlite`
- **Tables (18):** `folders`, `documents`, `annotations`, `tasks`, `alarms`, `study_sessions`, `schedule_items`, `quick_notes`, `activity_logs`, `device_activity`, `app_usage_events`, `screen_activity`, `notification_metadata`, `battery_history`, `network_usage`, `location_history`, `daily_activity_reports`, `monitoring_permissions`
- **Application ID (`Android`):** `com.example.personal_learning_os_client` (must not change)
- **Signing Config:** `debug` signing in `release` buildType (`apps/client/android/app/build.gradle.kts:26`)

---

## 5. Critical Preservation Risks & Immediate Red Flags

1. **Hardcoded Secret (`CRITICAL`):** `apps/ai_server/core/config.py:13` contains a hardcoded `GROQ_API_KEY` default string in version control. Must be rotated and replaced with `None` + environment/`.env` configuration (and never logged or committed again).
2. **Original PDF Mutation (`CRITICAL`):** `LocalPdfExportService.burnAnnotationsToPdf()` (`apps/client/lib/core/pdf/local_pdf_export_service.dart:169-171`) overwrites the target PDF file in place. Under the Preservation & Immutable Document directives, exports must write to `/LearningOS_Data/Exports/` and keep `Original_PDFs/` immutable.
3. **Unprotected Imported Files:** `LibraryScreen` stores the raw OS file path returned by `FilePicker` rather than copying imported files into app-private `Original_PDFs/` with SHA-256 content hashes (Android SAF URI/temp cache paths can expire or lose permissions).
4. **Synchronous Provider Hazard:** `annotationRepositoryProvider` (`apps/client/lib/core/database/annotation_repository.dart:100-101`) reads `ref.watch(databaseProvider).value` and throws if `null`, unlike the other repositories (`FutureProvider`).
5. **UI-Thread Synchronous File I/O:** `LocalPdfExportService` uses `file.existsSync()`, `file.readAsBytesSync()`, `file.writeAsBytesSync()`, and `MusicScreen` / `MainShell` use `listSync()` on the main isolate.
