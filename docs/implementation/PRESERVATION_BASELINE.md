# Preservation Baseline — Study Mastery

**Updated:** 2026-12-17  
**Execution Status:** Phase 11 Controlled In-App AI Automation (`VERIFIED`, ready for Phase 12 upon approval)

---

## 1. Git & Rollback Checkpoint

- **Repository Path:** `/home/prakash/main/studyapp`
- **Branch:** `main` tracking `origin` (`https://github.com/prakash2006-xl/study_app-upgrade-.git`)
- **Rollback Checkpoints:** `0b16a19` (Phase 0), `404394a` (Phase 1), `d12d17b` (Phase 2), `162a872` (Phase 3), `c647f98` (Phase 4), `39b941f` (Phase 5), `31b079b` (Phase 6), `01b0f7e` (Phase 7), `73bc700` (Phase 8), `3d2701d` (Phase 9), `aeddc7d` (Phase 10), `fc8a689` (Phase 11)
- **Phase 11 Changes (`fc8a689`):**
  - Controlled Automation OS (`lib/core/automation/*`): `automation_models.dart`, `automation_audit_logger.dart`, `automation_permission_manager.dart`, `controlled_tool_registry.dart`, `automation_action_executor.dart` (`AgentPlanner` + `AutomationActionExecutor`)
  - UI & Routing Integration: `automation_screen.dart` (`/automation`), `app_router.dart`, `settings_screen.dart`, `global_ai_chat.dart` (`/action ` automation support + explicit `AlertDialog` approval gate)
  - Phase 11 verification suite (`test/controlled_automation_test.dart`)

---

## 2. Environment & Toolchain Status

| Tool / SDK | Status on Host (Fedora 45 x86_64) | Notes |
|---|---|---|
| `git` | Installed (`2.56.1`) | Global identity configured |
| `flutter` / `dart` | Installed (`Flutter 3.50.3` / `Dart 3.14.3`) | `/home/prakash/.local/opt/flutter` + `~/.local/bin` |
| `gradle` | Installed (`9.3.1`) | `/home/prakash/.local/opt/gradle-9.3.1` + `~/.local/bin` |
| `java` / `javac` | Temurin JDK `21.0.13.1+2-LTS` (`/home/prakash/.local/opt/jdk-21`) | Configured via `flutter config --jdk-dir` and `JAVA_HOME` |
| Android SDK / `sdkmanager` / `adb` | Installed (`Platform 36`, `37.0`, `Build-Tools 36.0.0`, `37.0.0`, `NDK 28.2.13676358`, `CMake 3.22.1`, `adb 37.0.3`) | `/home/prakash/Android/Sdk`; licenses accepted; `flutter doctor` Android `[✓]` |
| `python3` | Installed (`3.15.2`, `pip 26.1.2`, `uv 0.13.17`) | AI server deps in `apps/ai_server/requirements.txt` not installed |

---

## 3. Verified Phase 11 Build & Test Results

- **`flutter analyze --no-fatal-infos --no-fatal-warnings`:** Exit `0` (`0` errors; `199` info/warning lints).
- **`flutter test` (Full Suite):** **`48 / 48` passed (`0` failures)** across all 14 test files (`upgrades_test.dart`, `database_migration_test.dart`, `family_insights_test.dart`, `widget_test.dart`, `metadata_manifest_test.dart`, `document_ingestion_test.dart`, `rag_engine_test.dart`, `ai_gateway_test.dart`, `model_marketplace_test.dart`, `local_tutor_test.dart`, `learning_os_test.dart`, `student_intelligence_test.dart`, `knowledge_graph_syllabus_test.dart`, `controlled_automation_test.dart`).
- **`flutter build apk --debug`:** Exit `0` -> `apps/client/build/app/outputs/flutter-apk/app-debug.apk` (`29.6s`).

---

## 4. Database & Identity Baseline

- **SQLite Version:** `5` (`18` preserved v4 tables + `23` additive v5 tables + `document_index` FTS5 + additive columns on `documents`, `tasks`, `study_sessions`).
- **Android Application ID:** `com.example.personal_learning_os_client` (unchanged).
- **Signing Config:** Unchanged (`debug` signing in `release` buildType in `android/app/build.gradle.kts`).
- **Credential Status:** Hardcoded `GROQ_API_KEY` removed from `apps/ai_server/core/config.py`.
