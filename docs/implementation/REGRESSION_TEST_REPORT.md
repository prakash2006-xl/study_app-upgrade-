# Regression & Baseline Test Report — Study Mastery

**Date:** 2026-12-17  
**Checkpoint Commit:** `c647f98` (Phase 4) + Phase 5 Working Tree (`StudyAiGateway`, `ModelRouter`, `UsageManager`, `LocalModelProvider`, `CloudModelProvider`)  
**Test Environment:** Fedora Linux 45 x86_64, Flutter `3.50.3`, Dart `3.14.3`, Temurin JDK `21.0.13.1+2-LTS`, AGP `9.1.1`, `sqflite_common_ffi 2.4.2+1`

---

## 1. Summary of Executed Checks (Phase 5 Verification)

| Suite / Command | Scope | Result | Pass / Fail Count | Notes |
|---|---|---|---|---|
| `flutter test` (full suite) | All 8 test files including `ai_gateway_test.dart` | **PASSED** | **`33 / 33` passed (`0` failed)** | Includes `2/2` new Phase 5 Hybrid Gateway suites (`00:07 +33: All tests passed!`) |
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | `apps/client/lib/` & `test/` | **PASSED (0 errors)** | `0` errors (`181` info/warning lints) | Verified after final Phase 5 edit |
| `flutter build apk --debug` | Android debug APK build (`assembleDebug`) | **PASSED** | **Exit `0`** | Built `build/app/outputs/flutter-apk/app-debug.apk` (`29.9s`) |

---

## 2. Phase 5 Capabilities Verified in Tests

- **Routing Modes & Consent Gate:** Verified `Offline First` never contacts cloud, `Balanced` blocks unconsented cloud escalation and prompts via `requiresCloudConsent`, and `Advanced` enforces daily request/token budgets via `UsageManager`.
- **Minimum-Context Cloud Privacy & Fallback:** Verified private documents (`allowCloudAi == false`) are excluded from cloud prompt envelopes, HTTPS is enforced for remote endpoints, and upstream cloud failures seamlessly fall back to `LocalModelProvider` without crashing or mutating the Knowledge Library.

---

## 3. Regressions Introduced

- **None detected.** All 33 tests across all 8 test files pass, `flutter analyze` reports 0 errors, and `app-debug.apk` compiles cleanly.
