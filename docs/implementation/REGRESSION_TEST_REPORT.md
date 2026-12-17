# Regression & Baseline Test Report — Study Mastery

**Date:** 2026-12-17  
**Baseline Commit:** `95d7833` + working-tree user-requested pre-directive upgrades (Library multi-file/folder import, Music Spotify Connect, Scribble/Serious Study brushes & Color Mixer)  
**Test Environment:** Fedora Linux 45 x86_64, Flutter `3.50.3`, Dart `3.14.3`, `sqflite_common_ffi 2.4.2+1`

---

## 1. Summary of Executed Checks

| Suite / Command | Scope | Result | Pass / Fail Count | Notes |
|---|---|---|---|---|
| `python3 -m py_compile` | `apps/ai_server/main.py`, `api/routes.py`, `core/*.py` | **PASSED** | 6 / 6 files | Syntax valid; server runtime blocked (Python deps not installed) |
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | `apps/client/lib/` & `test/` | **PASSED (0 errors)** | 0 errors | 167 total diagnostics across repo (0 errors; 0 warnings in new/modified upgrade files; pre-existing unused-import/local warnings in baseline files) |
| `flutter test test/upgrades_test.dart` | Multi-file/folder import, Spotify models & MusicScreen, 14 brushes, Color Mixer, legacy Stroke JSON compat | **PASSED** | **8 / 8 passed** | Verified in isolation and inside full `flutter test` run |
| `flutter test` (full suite) | `widget_test.dart` + `family_insights_test.dart` + `upgrades_test.dart` | **PARTIAL (`+11 -11`)** | **11 passed, 11 failed** | 8/8 `upgrades_test.dart` passed; 3/3 JSON/CSV export tests in `family_insights_test.dart` passed; 10 SQLite tests in `family_insights_test.dart` and 1 test in `widget_test.dart` failed due to pre-existing issues |
| `flutter build apk --debug` | Android APK build | **FAILED (AGP gate / transient network)** | 0 / 1 | AGP `9.1.0` in `android/settings.gradle.kts` < Flutter `3.50.3` minimum `9.1.1`. Under Temurin JDK 21 with `--android-skip-build-dependency-validation`, `JdkImageTransform` passed and `CMake 3.22.1` installed, then `dl.google.com` failed on transient DNS/TLS errors fetching `aapt2`/`core-ktx-1.13.1.aar`. |

---

## 2. Pre-Existing Baseline Failures (Observed Before Any Phase 1+ Changes)

1. **`apps/client/test/family_insights_test.dart` (10 failures):**
   - Outer `setUp()` (`lines 165-179`) calls `databaseFactory.openDatabase(inMemoryDatabasePath, ...)` without `singleInstance: false`, and nested `group()` `setUp()` calls `openDatabase(inMemoryDatabasePath, version: 4)` which reuses the already-open `:memory:` instance without running `onCreate`, causing `no such table: device_activity` / `app_usage_events` / `study_sessions`.
2. **`apps/client/test/widget_test.dart` (1 failure):**
   - `TopHeader` (`top_header.dart:17`) overflows horizontally (`RenderFlex` overflow at `502.0px` width) in the default 800x600 test viewport.
   - `tester.pumpAndSettle()` times out because `ClockCard` runs a 1-second `Timer.periodic` and `LibraryScreen` / `SummaryCardsRow` wait on unresolved async providers.
   - Line 64 asserts stale text `'No documents in your library.'`, whereas `LibraryScreen` renders `'No documents or folders here.'`.

---

## 3. Regressions Introduced by Current Pre-Directive Upgrades

- **None detected** in `upgrades_test.dart` (`8/8` pass) or `flutter analyze` (`0` errors).
- **Android APK compile verification** remains **PENDING** until JDK 21 completes installation and `assembleDebug` runs cleanly.
