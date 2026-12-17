# Regression & Baseline Test Report — Study Mastery

**Date:** 2026-12-17  
**Checkpoint Commit:** `73bc700` (Phase 8) + Phase 9 Working Tree (`StudentIntelligenceService`, `AnalyticsScreen` intelligence panel, `ClockCard` real study time)  
**Test Environment:** Fedora Linux 45 x86_64, Flutter `3.50.3`, Dart `3.14.3`, Temurin JDK `21.0.13.1+2-LTS`, AGP `9.1.1`, `sqflite_common_ffi 2.4.2+1`

---

## 1. Summary of Executed Checks (Phase 9 Verification)

| Suite / Command | Scope | Result | Pass / Fail Count | Notes |
|---|---|---|---|---|
| `flutter test` (full suite) | All 12 test files including `student_intelligence_test.dart` | **PASSED** | **`44 / 44` passed (`0` failed)** | Includes `3/3` new Phase 9 suites (`00:10 +44: All tests passed!`) |
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | `apps/client/lib/` & `test/` | **PASSED (0 errors)** | `0` errors (`189` info/warning lints) | Verified after final Phase 9 edit |
| `flutter build apk --debug` | Android debug APK build (`assembleDebug`) | **PASSED** | **Exit `0`** | Built `build/app/outputs/flutter-apk/app-debug.apk` (`26.1s`) |

---

## 2. Phase 9 Capabilities Verified in Tests

- **Real-Data Enforcement:** Empty SQLite database returns `0.0` readiness with `hasSufficientData == false` and explicit uncertainty disclaimer (zero invented statistics).
- **Learning Diagnostics & Recommendations:** Verifies weak-topic detection, repeated-mistake flagging, missing material detection, insufficient-practice detection, 7-day consistency, today's real session duration (`ClockCard`), and prioritized recommendations.
- **Uncertainty-Aware Exam Readiness:** Verifies bounded `[lowerBound, upperBound]` intervals calibrated by `dataCompleteness` and explicit non-guarantee notice.

---

## 3. Regressions Introduced

- **None detected.** All 44 tests across all 12 test files pass, `flutter analyze` has 0 errors, and `app-debug.apk` compiles cleanly.
