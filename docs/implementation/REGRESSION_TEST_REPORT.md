# Regression & Baseline Test Report — Study Mastery

**Date:** 2026-12-17  
**Checkpoint Commit:** `fc8a689` (Phase 11: Controlled In-App AI Automation) + Docs Working Tree  
**Test Environment:** Fedora Linux 45 x86_64, Flutter `3.50.3`, Dart `3.14.3`, Temurin JDK `21.0.13.1+2-LTS`, AGP `9.1.1`, `sqflite_common_ffi 2.4.2+1`

---

## 1. Summary of Executed Checks (Phase 11 Verification)

| Suite / Command | Scope | Result | Pass / Fail Count | Notes |
|---|---|---|---|---|
| `flutter test` (full suite) | All 14 test files including `controlled_automation_test.dart` | **PASSED** | **`48 / 48` passed (`0` failed)** | Verified (`00:16 +48: All tests passed!`) |
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | `apps/client/lib/` & `test/` | **PASSED (0 errors)** | `0` errors (`199` info/warning lints) | Verified after final Phase 11 edit |
| `flutter build apk --debug` | Android debug APK build (`assembleDebug`) | **PASSED** | **Exit `0`** | Built `build/app/outputs/flutter-apk/app-debug.apk` (`29.6s`) |

---

## 2. Phase 11 Capabilities Verified in Tests

- **Controlled Tool Execution & Post-Verification:** Verifies schema-validated execution of routine study tools (`search_documents`, `generate_quiz`, `generate_flashcards`, `create_revision_plan`, `summarize_chapter`, `analyze_learning_performance`), SQLite state verification, and persistent audit logging in `action_logs`.
- **Security Guards & Explicit Approval Enforcement:** Verifies blocking of shell commands, raw SQL (`DROP TABLE`), and path traversal (`../../etc/passwd`), redaction of credentials in audit summaries, refusal of unapproved document deletion, cloud-consent gating on external summaries, and approved sandboxed export + deletion.
- **Automation UI:** Verifies `AutomationScreen` renders registered policies and audit controls cleanly.

---

## 3. Regressions Introduced

- **None detected.** All 48 tests pass, `flutter analyze` has 0 errors, and `app-debug.apk` compiles cleanly.
