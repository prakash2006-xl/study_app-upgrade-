# Regression & Baseline Test Report — Study Mastery

**Date:** 2026-12-17  
**Checkpoint Commit:** `d12d17b` (Phase 2) + Phase 3 Working Tree (`DocumentIngestionService`, `DocumentExtractor`, `ContentChunker`, `ContentClassifier`, `OcrEngine`)  
**Test Environment:** Fedora Linux 45 x86_64, Flutter `3.50.3`, Dart `3.14.3`, Temurin JDK `21.0.13.1+2-LTS`, AGP `9.1.1`, `sqflite_common_ffi 2.4.2+1`

---

## 1. Summary of Executed Checks (Phase 3 Verification)

| Suite / Command | Scope | Result | Pass / Fail Count | Notes |
|---|---|---|---|---|
| `flutter test` (full suite) | `upgrades_test.dart` + `database_migration_test.dart` + `family_insights_test.dart` + `widget_test.dart` + `metadata_manifest_test.dart` + `document_ingestion_test.dart` | **PASSED** | **`28 / 28` passed (`0` failed)** | Includes `3/3` new Phase 3 suites (`00:06 +28: All tests passed!`) |
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | `apps/client/lib/` & `test/` | **PASSED (0 errors)** | `0` errors (`171` info/warning lints) | Verified after final Phase 3 edit |
| `flutter build apk --debug` | Android debug APK build (`assembleDebug`) | **PASSED** | **Exit `0`** | Built `build/app/outputs/flutter-apk/app-debug.apk` (`28.6s`) |

---

## 2. Phase 3 Capabilities Verified in Tests

- **Validation & Deduplication Guards:** Empty files and unsupported extensions (`.exe`) rejected cleanly by `DocumentValidators.validateFile`.
- **Batched Streaming Extraction (`PDF`, `DOCX`, `PPTX`, `TXT/MD`, conditional `OCR`):**
  - `TXT`/`MD` line-streamed without loading whole files into RAM, preserving headings, tables, formulas, and page breaks (`---`).
  - `DOCX` & `PPTX` pure-Dart ZIP/OOXML extraction preserving headings, tables, and slide numbers (`slide1`, `slide2`).
  - Multi-page `PDF` extracted in batches via `Syncfusion` with page citations and sparse/scanned OCR warning notices.
  - Image notes invoke conditional `OcrEngine` and trigger `needs_review` when extracted text is short/low confidence.
- **Offline `FTS5` Search & Content Classification:** `ContentClassifier` scores extracted text into subject/unit/multiple topics; `searchOffline` returns accurate `documentTitle` + `pageNumber` citations offline.

---

## 3. Regressions Introduced

- **None detected.** All 28 tests across all 6 test files pass, `flutter analyze` has 0 errors, and `app-debug.apk` compiles cleanly.
