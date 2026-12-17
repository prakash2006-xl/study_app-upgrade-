# Preservation Baseline — Study Mastery

**Recorded:** 2026-12-17  
**Execution Status:** Phase 0 Audit & Baseline Complete (`AWAITING APPROVAL` for Phase 1+ Master Upgrade)

---

## 1. Git & Rollback Checkpoint

- **Repository Path:** `/home/prakash/main/studyapp`
- **Branch:** `main` tracking `origin` (`https://github.com/prakash2006-xl/study_app-upgrade-.git`)
- **Base Commit:** `95d7833476b3cb8aa2426b4a0e932dc3cfea6667`
- **Pre-Directive User-Requested Upgrades Currently in Working Tree:**
  - Multi-file & recursive folder import (`FilesystemService`, `DocumentRepository`, `DocumentNotifierBatchImport`, `LibraryScreen`, `SafFolderImportHelper.kt`, `MainActivity.kt`)
  - Spotify connectivity (`SpotifyService`, `MusicScreen`, `pubspec.yaml`, `AndroidManifest.xml`)
  - 14 drawing/coloring brushes, expanded palettes, interactive Color Mixer, and non-destructive PDF export (`shared/drawing/*`, `ScribbleScreen`, `SeriousStudyScreen`, `LocalPdfExportService`)
  - Verification tests (`test/upgrades_test.dart`: `8/8` passing)
- **Rollback Strategy:** Commit or tag the verified current state cleanly before starting Phase 1 database evolution (`v4 -> v5`). Keep `database.sqlite` backups in `LearningOS_Data/Backups/` before any schema migration.

---

## 2. Environment & Toolchain Status

| Tool / SDK | Status on Host (Fedora 45 x86_64) | Notes |
|---|---|---|
| `git` | Installed (`2.56.1`) | Global identity configured |
| `flutter` / `dart` | Installed (`Flutter 3.50.3` / `Dart 3.14.3`) | `/home/prakash/.local/opt/flutter` + `~/.local/bin` |
| `gradle` | Installed (`9.3.1`) | `/home/prakash/.local/opt/gradle-9.3.1` + `~/.local/bin` |
| Android SDK / `sdkmanager` / `adb` | Installed (`Platform 36`, `37.0`, `Build-Tools 36.0.0`, `37.0.0`, `NDK 28.2.13676358`, `adb 37.0.3`) | `/home/prakash/Android/Sdk`; licenses accepted; `flutter doctor` Android `[✓]` |
| `java` / `javac` | Temurin JDK `21.0.13.1+2-LTS` (`/home/prakash/.local/opt/jdk-21`) | Configured via `flutter config --jdk-dir` and `JAVA_HOME` (replaced OpenJDK 27 for AGP `jlink` compatibility) |
| Android SDK / `sdkmanager` / `adb` | Installed (`Platform 36`, `37.0`, `Build-Tools 36.0.0`, `37.0.0`, `NDK 28.2.13676358`, `CMake 3.22.1`, `adb 37.0.3`) | `/home/prakash/Android/Sdk`; licenses accepted; `flutter doctor` Android `[✓]` |
| `python3` | Installed (`3.15.2`, `pip 26.1.2`, `uv 0.13.17`) | AI server deps in `apps/ai_server/requirements.txt` not installed |

---

## 3. Baseline Build & Test Results

- **`python3 -m py_compile` (AI Server):** Passed (`6/6` files).
- **`flutter analyze --no-fatal-infos --no-fatal-warnings`:** Passed (`0` errors; `167` info/warning lints; `0` warnings in upgraded files).
- **`flutter test`:** **`+11 -11`** (`8/8` pass in `upgrades_test.dart`; `3/3` export tests pass in `family_insights_test.dart`; `10` SQLite tests in `family_insights_test.dart` fail due to shared `:memory:` `setUp()`; `1` test in `widget_test.dart` fails due to `TopHeader` overflow, `ClockCard` timer `pumpAndSettle` timeout, and stale assertion text).
- **`flutter build apk --debug`:** Fails on Flutter AGP version gate (`9.1.0` < `9.1.1`). With `--android-skip-build-dependency-validation` under Temurin JDK 21, `JdkImageTransform` passed and `CMake 3.22.1` installed, then Gradle failed on transient `dl.google.com` artifact download errors (`Temporary failure in name resolution` / `Remote host terminated the handshake` fetching `core-ktx-1.13.1.aar`).

---

## 4. Database & Identity Baseline

- **SQLite Version:** `4` (`18` tables; `FamilyInsights` uses 9 tables).
- **Android Application ID:** `com.example.personal_learning_os_client` (must not change).
- **Signing Config:** `debug` signing in `release` buildType (`android/app/build.gradle.kts`).
- **Critical Pre-Existing Security Risk:** `GROQ_API_KEY` hardcoded in `apps/ai_server/core/config.py:13`.
