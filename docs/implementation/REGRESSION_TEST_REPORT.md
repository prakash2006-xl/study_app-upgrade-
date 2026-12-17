# Regression & Baseline Test Report — Study Mastery

**Date:** 2026-12-17  
**Checkpoint Commit:** `4d8b228` + Phase 6 Verification Working Tree (`ModelCatalog`, `ModelDownloadManager`, `LocalRuntimeMemoryManager`, `ModelMarketplaceService`, `ModelManagerScreen`)  
**Test Environment:** Fedora Linux 45 x86_64, Flutter `3.50.3`, Dart `3.14.3`, Temurin JDK `21.0.13.1+2-LTS`, AGP `9.1.1`, `sqflite_common_ffi 2.4.2+1`

---

## 1. Summary of Executed Checks (Phase 6 Verification)

| Suite / Command | Scope | Result | Pass / Fail Count | Notes |
|---|---|---|---|---|
| `flutter test` (full suite) | All 9 test files including `model_marketplace_test.dart` | **PASSED** | **`36 / 36` passed (`0` failed)** | Includes `3/3` new Phase 6 suites (`00:10 +36: All tests passed!`) |
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | `apps/client/lib/` & `test/` | **PASSED (0 errors)** | `0` errors (`185` info/warning lints) | Verified after final Phase 6 edit |
| `flutter build apk --debug` | Android debug APK build (`assembleDebug`) | **PASSED** | **Exit `0`** | Built `build/app/outputs/flutter-apk/app-debug.apk` (`40.7s`) |

---

## 2. Phase 6 Capabilities Verified in Tests

- **2–4 GB Device Compatibility Gating:** Verified 2 GB devices reject 0.5B–1B local LLMs (while permitting lightweight embedding/OCR packs), 3 GB enforces `<= 768` context limits on Qwen 0.5B, and 4+ GB allows Gemma 3 1B activation.
- **Corrupt Reject & Resumable Installs:** Verified SHA-256 mismatch rejects/deletes `.part` temp files before install, HTTP `Range` (`206 Partial Content`) resumes partial downloads, and smoke checks run before activation.
- **Memory Management & Study Data Isolation:** Verified single-large-LLM residency, OS memory-pressure unloading (`didHaveMemoryPressure`), and full preservation of `documents` + study records when uninstalling models.

---

## 3. Regressions Introduced

- **None detected.** All 36 tests across all 9 test files pass, `flutter analyze` has 0 errors, and `app-debug.apk` compiles cleanly. Physical Android device LLM throughput/thermal benchmarks remain explicitly flagged in `AI_MODEL_BENCHMARKS.md`.
