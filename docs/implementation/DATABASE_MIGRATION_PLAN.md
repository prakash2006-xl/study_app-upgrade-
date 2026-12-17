# Database Migration Plan — Study Mastery

**Date:** 2026-12-17  
**Authoritative Store:** SQLite (`<appDocDir>/LearningOS_Data/database.sqlite`)  
**Current Schema Version:** `5` (upgraded from `4` via additive migration)  
**Status:** `v4 -> v5 IMPLEMENTED & VERIFIED (v5 -> v6 planned for Phases 7–9)`

---

## 1. Existing SQLite v4 Schema (Must Be Preserved 100%)

18 tables currently exist in `DatabaseService` (`apps/client/lib/core/database/database_service.dart`):
1. `folders` (`id`, `name`, `parent_id`, `created_at`)
2. `documents` (`id`, `title`, `file_path`, `folder_id`, `added_at`, `last_opened_at`)
3. `annotations` (`id`, `document_id` FK -> `documents.id ON DELETE CASCADE`, `page`, `type`, `geometry`, `content`, `created_at`)
4. `tasks` (`id`, `title`, `is_completed`, `due_date`, `created_at`, `category`, `priority`)
5. `alarms` (`id`, `label`, `time_milliseconds`, `is_enabled`, `created_at`)
6. `study_sessions` (`id`, `start_time`, `end_time`, `duration_seconds`, `created_at`)
7. `schedule_items` (`id`, `title`, `scheduled_time`, `is_completed`, `created_at`)
8. `quick_notes` (`id`, `title`, `content`, `created_at`)
9. `activity_logs` (`id`, `description`, `icon_type`, `created_at`)
10–18. **Family Insights v4 tables:** `device_activity`, `app_usage_events`, `screen_activity`, `notification_metadata`, `battery_history`, `network_usage`, `location_history`, `daily_activity_reports`, `monitoring_permissions`

### Pre-Existing Migration Risks Found in Audit
- `_upgradeSchema` (`database_service.dart:303`) does not wrap multi-step DDL in an explicit transaction (`db.transaction(...)`) and does not back up `database.sqlite` before upgrading.
- `PRAGMA foreign_keys = ON` is not explicitly enabled in `onConfigure`.
- `folders` and `documents` use `parent_id` and `folder_id` without foreign-key indexes or soft-migration guards if a parent folder is deleted.

---

## 2. Additive Migration Strategy (Zero Destructive DDL)

Every future migration (`v5`+) MUST follow these rules:
1. **Backup Before Upgrade:** Before opening `openDatabase` at a higher version, copy existing `database.sqlite` (and `-wal`/`-shm` if present) to `<appDocDir>/LearningOS_Data/Backups/database_v<old>_<timestamp>.sqlite`.
2. **Additive Only:** Only `CREATE TABLE IF NOT EXISTS`, `CREATE INDEX IF NOT EXISTS`, `CREATE VIRTUAL TABLE IF NOT EXISTS ... USING fts5(...)`, and `ALTER TABLE ... ADD COLUMN` are permitted. Never `DROP TABLE`, `TRUNCATE`, or overwrite user rows.
3. **Transactional Execution:** Run each version step inside `db.transaction` (or SQLite `onUpgrade` transaction) and verify table/column presence post-migration.
4. **Reuse Existing Entities:**
   - Extend `documents` additively (e.g., `file_type`, `content_hash`, `relative_path`, `page_count`, `extraction_status`, `indexing_status`, `updated_at`) rather than creating a second documents table.
   - Extend `tasks` additively (e.g., `topic_id`, `document_id`, `estimated_minutes`) rather than replacing `tasks`.
   - Extend `study_sessions` additively (e.g., `subject_id`, `topic_id`, `document_id`, `pages_covered`, `interruptions`) rather than replacing `study_sessions`.
   - Keep `activity_logs` for the dashboard UI feed and add `action_logs` for controlled AI/security audit trails.

---

## 3. Planned Additive Schema Increments

### Migration v4 -> v5 (Phase 1 Foundation & Metadata Hierarchy)
- **Additive `ALTER TABLE` columns:**
  - `documents`: `file_type TEXT`, `content_hash TEXT`, `relative_path TEXT`, `page_count INTEGER DEFAULT 0`, `extraction_status TEXT DEFAULT 'pending'`, `indexing_status TEXT DEFAULT 'pending'`, `updated_at INTEGER`
  - `tasks`: `topic_id TEXT`, `document_id TEXT`, `estimated_minutes INTEGER DEFAULT 0`
  - `study_sessions`: `subject_id TEXT`, `topic_id TEXT`, `document_id TEXT`, `pages_covered INTEGER DEFAULT 0`, `interruptions INTEGER DEFAULT 0`
- **New tables (all `IF NOT EXISTS`):**
  - `subjects` (`id`, `name`, `description`, `color_hex`, `created_at`, `updated_at`)
  - `units` (`id`, `subject_id`, `name`, `order_index`, `created_at`)
  - `topics` (`id`, `unit_id`, `parent_topic_id`, `name`, `summary`, `created_at`)
  - `document_topics` (`id`, `document_id`, `topic_id`, `confidence`, `is_user_confirmed`, `source`, `created_at`)
  - `document_chunks` (`id`, `document_id`, `page_number`, `chunk_index`, `heading`, `content`, `token_estimate`, `created_at`)
  - `document_index` (`FTS5` virtual table on `chunk_id`, `document_id`, `title`, `heading`, `content`, with fallback `LIKE` search if a platform lacks FTS5)
  - `embeddings` (`id`, `chunk_id`, `model_id`, `dimensions`, `vector_blob`, `created_at`)
  - `classification_results` (`id`, `document_id`, `predicted_subject`, `predicted_unit`, `predicted_topics_json`, `keywords_json`, `doc_type`, `confidence`, `status`, `created_at`)
  - `document_versions` (`id`, `document_id`, `version_number`, `content_hash`, `relative_path`, `created_at`)
  - `document_permissions` (`id`, `document_id`, `allow_local_ai`, `allow_cloud_ai`, `updated_at`)
  - `ingestion_jobs` (`id`, `document_id`, `job_type`, `state`, `progress`, `attempts`, `last_error`, `checkpoint_json`, `created_at`, `updated_at`)
  - `knowledge_relationships` (`id`, `source_topic_id`, `target_topic_id`, `relationship_type`, `weight`, `created_at`)
  - `model_registry` (`id`, `name`, `provider`, `task_type`, `runtime`, `quantization`, `file_size_bytes`, `sha256`, `local_path`, `status`, `is_active`, `installed_at`)
  - `ai_usage` (`id`, `provider`, `model_id`, `mode`, `prompt_tokens`, `completion_tokens`, `latency_ms`, `created_at`)
  - `action_logs` (`id`, `actor`, `tool_name`, `args_summary`, `approval_required`, `approved`, `status`, `result_summary`, `created_at`)
  - `student_memory` (`id`, `topic_id`, `memory_key`, `memory_value`, `confidence`, `updated_at`)

### Migration v5 -> v6 (Phases 7–9 Tutor, Learning OS & Student Intelligence)
- `conversations` (`id`, `document_id`, `topic_id`, `title`, `mode`, `created_at`, `updated_at`)
- `messages` (`id`, `conversation_id`, `sender`, `content`, `citations_json`, `provider`, `created_at`)
- `quizzes` (`id`, `title`, `subject_id`, `topic_id`, `document_id`, `difficulty`, `created_at`)
- `quiz_questions` (`id`, `quiz_id`, `question_type`, `prompt`, `options_json`, `correct_answer`, `explanation`, `source_ref_json`)
- `quiz_attempts` (`id`, `quiz_id`, `score`, `total_questions`, `answers_json`, `completed_at`)
- `flashcards` (`id`, `topic_id`, `document_id`, `front`, `back`, `ease_factor`, `interval_days`, `repetitions`, `next_review_at`, `lapses`, `updated_at`)
- `revision_plans` (`id`, `title`, `subject_id`, `topic_id`, `exam_date`, `scheduled_date`, `priority`, `is_completed`, `created_at`)
- `topic_mastery` (`id`, `topic_id`, `mastery_score`, `quiz_accuracy`, `flashcard_retention`, `mistake_count`, `last_studied_at`, `updated_at`)

---

## 4. Verification & Rollback Protocol

1. Copy a populated v4 database (with `documents`, `annotations`, `tasks`, `study_sessions`, and all 9 `family_insights` rows) before running `v4 -> v5` in `sqflite_common_ffi` tests.
2. Assert every existing row and ID survives migration untouched.
3. Verify `PRAGMA integrity_check` returns `ok`.
4. Verify restore from backup file recovers pre-migration state cleanly if a simulated failure aborts migration.
