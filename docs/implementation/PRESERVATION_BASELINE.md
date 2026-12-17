# Preservation Baseline — Study Mastery

**Updated:** 2026-12-17  
**Execution Status:** Phase 2 Local Metadata & Knowledge Manifest Engine Complete (`VERIFIED`, ready for Phase 3 upon approval)

---

## 1. Git & Rollback Checkpoint

- **Repository Path:** `/home/prakash/main/studyapp`
- **Branch:** `main` tracking `origin` (`https://github.com/prakash2006-xl/study_app-upgrade-.git`)
- **Rollback Checkpoints:** `0b16a19` (Phase 0 + Pre-Directive Upgrades), `404394a` (Phase 1 SQLite v5 & Build Stabilization)
- **Phase 2 Changes (Ready to Commit Upon Verification):**
  - `FilesystemService`: portable `manifest.json` path, relative-reference sanitizer (`toRelativePath`, `isSafeRelativePath`, `resolveRelativePath`), and streaming `computeFileSha256`
  - `DocumentRepository`: backward-compatible v5 metadata fields (`fileType`, `contentHash`, `relativePath`, `pageCount`, `extractionStatus`, `indexingStatus`, `updatedAt`) with column-aware `insertDocument` supporting both v4 and v5 schemas
  - Core Metadata & Manifest Engine (`lib/core/metadata/*`): `metadata_models.dart`, `metadata_repository.dart`, `knowledge_manifest_service.dart`, `metadata_service.dart`
  - Library Integration & Inspector UI (`document_provider.dart`, `library_screen.dart`, `metadata_inspector_sheet.dart`)
  - Verification suite (`test/metadata_manifest_test.dart`)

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

## 3. Verified Phase 2 Build & Test Results

- **`flutter analyze --no-fatal-infos --no-fatal-warnings`:** Exit `0` (`0` errors; `166` info/warning lints).
- **`flutter test` (Full Suite):** **`25 / 25` passed (`0` failures)** across `upgrades_test.dart` (`8/8`), `database_migration_test.dart` (`1/1`), `family_insights_test.dart` (`13/13`), `widget_test.dart` (`1/1`), and `metadata_manifest_test.dart` (`2/2`).
- **`flutter build apk --debug`:** Exit `0` -> `apps/client/build/app/outputs/flutter-apk/app-debug.apk`.

---

## 4. Database & Identity Baseline

- **SQLite Version:** `5` (`18` preserved v4 tables + `23` additive v5 tables + `document_index` FTS5 + additive columns on `documents`, `tasks`, `study_sessions`).
- **Android Application ID:** `com.example.personal_learning_os_client` (unchanged).
- **Signing Config:** Unchanged (`debug` signing in `release` buildType in `android/app/build.gradle.kts`).
- **Credential Status:** Hardcoded `GROQ_API_KEY` removed from `apps/ai_server/core/config.py`.
