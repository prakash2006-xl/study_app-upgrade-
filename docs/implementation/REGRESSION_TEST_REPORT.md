# Regression & Baseline Test Report — Study Mastery

**Date:** 2026-12-17  
**Checkpoint Commit:** `0b16a19` (Phase 0 Baseline) + Phase 1 Working Tree (`v5` schema, backup/restore, overflow fixes, secret cleanup)  
**Test Environment:** Fedora Linux 45 x86_64, Flutter `3.50.3`, Dart `3.14.3`, Temurin JDK `21.0.13.1+2-LTS`, AGP `9.1.1`, `sqflite_common_ffi 2.4.2+1`

---

## 1. Summary of Executed Checks (Phase 1 Verification)

| Suite / Command | Scope | Result | Pass / Fail Count | Notes |
|---|---|---|---|---|
| `python3 -m py_compile` | `apps/ai_server/core/config.py` and Python modules | **PASSED** | Exit `0` | Hardcoded `GROQ_API_KEY` removed (`Optional[str] = None`); `.env.example` added |
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | `apps/client/lib/` & `test/` | **PASSED (0 errors)** | `0` errors (`165` info/warning lints) | Verified after final edit |
| `flutter test` (full suite) | `upgrades_test.dart` + `database_migration_test.dart` + `family_insights_test.dart` + `widget_test.dart` | **PASSED** | **`23 / 23` passed (`0` failed)** | `8/8` upgrades, `1/1` v4->v5 migration & backup/restore, `13/13` Family Insights, `1/1` MainShell widget navigation |
| `flutter build apk --debug` | Android debug APK build (`assembleDebug`) | **PASSED** | **Exit `0`** | Built `build/app/outputs/flutter-apk/app-debug.apk` (`191M`) in `438.5s` |

---

## 2. Pre-Existing Baseline Issues Resolved in Phase 1

1. **`apps/client/test/family_insights_test.dart` (previously 10 failures -> now `13/13` passing):**
   - Added `singleInstance: false` on in-memory `sqflite_common_ffi` databases and fixed isolated temp-file setup for `v3 -> v4` migration test.
2. **`apps/client/test/widget_test.dart` + Dashboard widgets (previously failing -> now `1/1` passing):**
   - Fixed `RenderFlex` layout overflows across `DashboardScreen` (switched layout breakpoint from `MediaQuery.of(context).size.width` to `constraints.maxWidth`), `TopHeader`, `SummaryCardsRow`, `PremiumSidebar`, `SeriousStudyTile`, `FocusTimer`, and `KeepFocused`.
   - Updated stale Library assertion text to `'No documents or folders here.'` and mocked `FolderNotifier` + dashboard notifiers (`AlarmNotifier`, `StudySessionNotifier`, `ScheduleItemNotifier`, `QuickNoteNotifier`, `ActivityLogNotifier`) to prevent fakeAsync `sqflite` lock timers in widget tests.
3. **Android Build Gate & Java Toolchain (previously blocked -> now `app-debug.apk` built):**
   - Bumped `com.android.application` from `9.1.0` to `9.1.1` in `apps/client/android/settings.gradle.kts` under Temurin JDK `21.0.13.1+2-LTS`.
4. **Hardcoded API Key Security Risk (`apps/ai_server/core/config.py` -> resolved):**
   - Removed literal `GROQ_API_KEY` default and created `apps/ai_server/.env.example`.

---

## 3. Regressions Introduced

- **None detected.** All 23 unit, migration, Family Insights, upgrade, and widget navigation tests pass, `flutter analyze` reports 0 errors, and `app-debug.apk` compiles cleanly.
