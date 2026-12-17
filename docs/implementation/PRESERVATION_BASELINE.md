# Preservation Baseline — Study Mastery

**Updated:** 2026-12-17  
**Execution Status:** Phase 1 Foundation & Database Evolution Complete (`VERIFIED`, ready for Phase 2 upon approval)

---

## 1. Git & Rollback Checkpoint

- **Repository Path:** `/home/prakash/main/studyapp`
- **Branch:** `main` tracking `origin` (`https://github.com/prakash2006-xl/study_app-upgrade-.git`)
- **Phase 0 Baseline Commit:** `0b16a19` (clean rollback checkpoint containing Phase 0 docs + pre-directive user-requested upgrades)
- **Phase 1 Changes (Ready to Commit Upon Verification):**
  - SQLite v5 additive schema evolution, `PRAGMA foreign_keys = ON`, header-based `user_version` check, `LearningOS_Data/Backups` pre-migration backup & restore helpers, and `integrity_check` (`DatabaseService`, `FilesystemService`, `annotation_repository.dart`)
  - Dashboard responsive `RenderFlex` overflow fixes (`dashboard_screen.dart`, `top_header.dart`, `summary_cards.dart`, `premium_sidebar.dart`, `serious_study_tile.dart`, `focus_timer.dart`, `keep_focused.dart`)
  - AGP bump `9.1.0 -> 9.1.1` (`android/settings.gradle.kts`)
  - Security remediation: removed hardcoded `GROQ_API_KEY` from `apps/ai_server/core/config.py`, added `apps/ai_server/.env.example`
  - Test stabilization & new migration suite (`test/database_migration_test.dart`, `test/family_insights_test.dart`, `test/widget_test.dart`)
- **Rollback Strategy:** `0b16a19` remains intact on `main`; runtime `database.sqlite` is backed up to `LearningOS_Data/Backups/` before any v4 -> v5 upgrade.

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

## 3. Verified Phase 1 Build & Test Results

- **`python3 -m py_compile` (`apps/ai_server`):** Exit `0`.
- **`flutter analyze --no-fatal-infos --no-fatal-warnings`:** Exit `0` (`0` errors; `165` info/warning lints).
- **`flutter test` (Full Suite):** **`23 / 23` passed (`0` failures)** across `upgrades_test.dart` (`8/8`), `database_migration_test.dart` (`1/1`), `family_insights_test.dart` (`13/13`), and `widget_test.dart` (`1/1`).
- **`flutter build apk --debug`:** Exit `0` -> `apps/client/build/app/outputs/flutter-apk/app-debug.apk` (`191M`).

---

## 4. Database & Identity Baseline

- **SQLite Version:** `5` (`18` preserved v4 tables + `23` additive v5 tables + `document_index` FTS5 + additive columns on `documents`, `tasks`, `study_sessions`).
- **Android Application ID:** `com.example.personal_learning_os_client` (unchanged).
- **Signing Config:** Unchanged (`debug` signing in `release` buildType in `android/app/build.gradle.kts`).
- **Credential Status:** Hardcoded `GROQ_API_KEY` removed from `apps/ai_server/core/config.py`.
