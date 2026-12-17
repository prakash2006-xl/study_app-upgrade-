# Regression & Baseline Test Report — Study Mastery

**Date:** 2026-12-17  
**Checkpoint Commit:** `404394a` (Phase 1) + Phase 2 Working Tree (`MetadataRepository`, `KnowledgeManifestService`, `MetadataService`, `MetadataInspectorSheet`)  
**Test Environment:** Fedora Linux 45 x86_64, Flutter `3.50.3`, Dart `3.14.3`, Temurin JDK `21.0.13.1+2-LTS`, AGP `9.1.1`, `sqflite_common_ffi 2.4.2+1`

---

## 1. Summary of Executed Checks (Phase 2 Verification)

| Suite / Command | Scope | Result | Pass / Fail Count | Notes |
|---|---|---|---|---|
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | `apps/client/lib/` & `test/` | **PASSED (0 errors)** | `0` errors (`166` info/warning lints) | Verified after final Phase 2 edit (`0` new errors/warnings) |
| `flutter test` (full suite) | `upgrades_test.dart` + `database_migration_test.dart` + `family_insights_test.dart` + `widget_test.dart` + `metadata_manifest_test.dart` | **PASSED** | **`25 / 25` passed (`0` failed)** | `8/8` upgrades, `1/1` v4->v5 migration, `13/13` Family Insights, `1/1` MainShell widget navigation, `2/2` Phase 2 metadata & manifest engine |
| `flutter build apk --debug` | Android debug APK build (`assembleDebug`) | **PASSED** | **Exit `0`** | Built `build/app/outputs/flutter-apk/app-debug.apk` in `35.8s` |

---

## 2. Phase 2 Capabilities Verified in Tests

- **Subject -> Unit -> Topic -> Subtopic Hierarchy & M:N Document Links:** Verified in `metadata_manifest_test.dart` alongside user confirmation overrides and knowledge relationships (`prerequisite`).
- **Duplicate Hash Detection, Versioning & Permissions:** Verified streaming SHA-256 hashing (`FilesystemService.computeFileSha256`), duplicate grouping, version tracking, stale hash detection (`hash_mismatch`), and default Cloud AI restriction (`allowCloudAi == false`).
- **Atomic Knowledge Manifest & Approval-Gated Import:** Verified `manifest.json` v1 export without absolute paths or secrets, atomic `.tmp`/`.bak` rotation and corruption recovery, v0 -> v1 migration, strict rejection of API keys/absolute paths/traversal/`schema_version > 1`, sync detection, and explicit user-approval enforcement on import.

---

## 3. Regressions Introduced

- **None detected.** All 25 tests across all 5 test files pass, `flutter analyze` has 0 errors, and `app-debug.apk` builds cleanly.
