import 'automation_models.dart';

/// Canonical allowlist and strict parameter schemas for every permitted or
/// approval-gated automation tool in Study Mastery.
class ControlledToolRegistry {
  final Map<String, ToolSchema> _schemas;

  ControlledToolRegistry({List<ToolSchema>? customSchemas})
      : _schemas = {
          for (final schema in (customSchemas ?? defaultSchemas)) schema.name: schema,
        };

  ToolSchema? getSchema(String toolName) => _schemas[toolName.trim()];

  List<ToolSchema> get allSchemas => List.unmodifiable(_schemas.values);

  List<ToolSchema> get routineSchemas =>
      _schemas.values.where((s) => s.riskLevel == ToolRiskLevel.routine).toList(growable: false);

  List<ToolSchema> get approvalRequiredSchemas => _schemas.values
      .where((s) => s.riskLevel == ToolRiskLevel.approvalRequired)
      .toList(growable: false);

  static const List<ToolSchema> defaultSchemas = [
    // --- Routine Permitted Actions ---
    ToolSchema(
      name: 'search_documents',
      title: 'Search Imported Documents',
      description: 'Search indexed study documents offline with metadata and FTS5 filtering.',
      riskLevel: ToolRiskLevel.routine,
      parameters: [
        ToolParameterSpec(
          name: 'query',
          type: ToolParamType.string,
          required: true,
          description: 'Search query across imported study documents.',
        ),
        ToolParameterSpec(
          name: 'documentId',
          type: ToolParamType.string,
          description: 'Optional document ID scope.',
          maxLength: 80,
        ),
        ToolParameterSpec(
          name: 'topicId',
          type: ToolParamType.string,
          description: 'Optional topic ID scope.',
          maxLength: 80,
        ),
      ],
    ),
    ToolSchema(
      name: 'retrieve_study_material',
      title: 'Retrieve & Explain Study Material',
      description: 'Retrieve document-grounded passages and return cited explanation.',
      riskLevel: ToolRiskLevel.routine,
      parameters: [
        ToolParameterSpec(
          name: 'query',
          type: ToolParamType.string,
          required: true,
          description: 'Concept or question to answer from study materials.',
        ),
        ToolParameterSpec(
          name: 'documentId',
          type: ToolParamType.string,
          description: 'Optional document ID scope.',
          maxLength: 80,
        ),
        ToolParameterSpec(
          name: 'topicId',
          type: ToolParamType.string,
          description: 'Optional topic ID scope.',
          maxLength: 80,
        ),
      ],
    ),
    ToolSchema(
      name: 'generate_quiz',
      title: 'Generate Practice Quiz',
      description: 'Generate an offline document-grounded MCQ & short-answer quiz.',
      riskLevel: ToolRiskLevel.routine,
      parameters: [
        ToolParameterSpec(
          name: 'title',
          type: ToolParamType.string,
          required: true,
          description: 'Quiz title.',
          maxLength: 120,
        ),
        ToolParameterSpec(
          name: 'documentId',
          type: ToolParamType.string,
          description: 'Optional source document ID.',
          maxLength: 80,
        ),
        ToolParameterSpec(
          name: 'topicId',
          type: ToolParamType.string,
          description: 'Optional source topic ID.',
          maxLength: 80,
        ),
        ToolParameterSpec(
          name: 'difficulty',
          type: ToolParamType.string,
          description: 'easy, medium, or hard.',
          allowedValues: ['easy', 'medium', 'hard'],
        ),
        ToolParameterSpec(
          name: 'maxQuestions',
          type: ToolParamType.intValue,
          description: 'Maximum questions to create (1..15).',
          minValue: 1,
          maxValue: 15,
        ),
      ],
    ),
    ToolSchema(
      name: 'generate_flashcards',
      title: 'Generate Flashcards',
      description: 'Extract active-recall flashcards from imported study passages.',
      riskLevel: ToolRiskLevel.routine,
      parameters: [
        ToolParameterSpec(
          name: 'documentId',
          type: ToolParamType.string,
          description: 'Optional source document ID.',
          maxLength: 80,
        ),
        ToolParameterSpec(
          name: 'topicId',
          type: ToolParamType.string,
          description: 'Optional source topic ID.',
          maxLength: 80,
        ),
        ToolParameterSpec(
          name: 'maxCards',
          type: ToolParamType.intValue,
          description: 'Maximum flashcards to generate (1..20).',
          minValue: 1,
          maxValue: 20,
        ),
      ],
    ),
    ToolSchema(
      name: 'summarize_chapter',
      title: 'Summarize Chapter',
      description: 'Create a structured grounded summary for a chapter or topic.',
      riskLevel: ToolRiskLevel.routine,
      parameters: [
        ToolParameterSpec(
          name: 'query',
          type: ToolParamType.string,
          required: true,
          description: 'Chapter title or topic to summarize.',
        ),
        ToolParameterSpec(
          name: 'documentId',
          type: ToolParamType.string,
          description: 'Optional document ID.',
          maxLength: 80,
        ),
        ToolParameterSpec(
          name: 'topicId',
          type: ToolParamType.string,
          description: 'Optional topic ID.',
          maxLength: 80,
        ),
      ],
    ),
    ToolSchema(
      name: 'create_revision_plan',
      title: 'Create New Revision Plan',
      description: 'Propose and save a weak-topic revision schedule without modifying existing items.',
      riskLevel: ToolRiskLevel.routine,
      parameters: [
        ToolParameterSpec(
          name: 'examDateIso',
          type: ToolParamType.string,
          required: true,
          description: 'Target exam date in ISO-8601 format (e.g. 2026-12-30).',
          maxLength: 40,
        ),
        ToolParameterSpec(
          name: 'subjectId',
          type: ToolParamType.string,
          description: 'Optional subject ID.',
          maxLength: 80,
        ),
        ToolParameterSpec(
          name: 'maxTopicsPerDay',
          type: ToolParamType.intValue,
          description: 'Topics scheduled per day (1..6).',
          minValue: 1,
          maxValue: 6,
        ),
      ],
    ),
    ToolSchema(
      name: 'analyze_learning_performance',
      title: 'Analyze Recorded Learning Performance',
      description: 'Compute real topic mastery, repeated mistakes, and readiness interval.',
      riskLevel: ToolRiskLevel.routine,
      parameters: [
        ToolParameterSpec(
          name: 'includeReadiness',
          type: ToolParamType.boolValue,
          description: 'Whether to include bounded exam-readiness uncertainty breakdown.',
        ),
      ],
    ),

    // --- Approval-Required Actions ---
    ToolSchema(
      name: 'delete_document',
      title: 'Delete Imported Document',
      description: 'Remove an imported document record from the local library (requires approval).',
      riskLevel: ToolRiskLevel.approvalRequired,
      parameters: [
        ToolParameterSpec(
          name: 'documentId',
          type: ToolParamType.string,
          required: true,
          description: 'ID of document to delete.',
          maxLength: 80,
        ),
      ],
    ),
    ToolSchema(
      name: 'modify_existing_schedule',
      title: 'Modify Existing Revision Schedule',
      description: 'Reschedule, mark done, or remove an existing revision plan entry (requires approval).',
      riskLevel: ToolRiskLevel.approvalRequired,
      parameters: [
        ToolParameterSpec(
          name: 'planId',
          type: ToolParamType.string,
          required: true,
          description: 'Existing revision plan row ID.',
          maxLength: 80,
        ),
        ToolParameterSpec(
          name: 'newDateIso',
          type: ToolParamType.string,
          description: 'New scheduled ISO-8601 date.',
          maxLength: 40,
        ),
        ToolParameterSpec(
          name: 'isCompleted',
          type: ToolParamType.boolValue,
          description: 'Mark item completed/incomplete.',
        ),
        ToolParameterSpec(
          name: 'deleteItem',
          type: ToolParamType.boolValue,
          description: 'Remove the existing revision schedule entry.',
        ),
      ],
    ),
    ToolSchema(
      name: 'export_private_data',
      title: 'Export Private Study Snapshot',
      description: 'Export knowledge manifest or sanitized analytics snapshot to app Exports folder (requires approval).',
      riskLevel: ToolRiskLevel.approvalRequired,
      parameters: [
        ToolParameterSpec(
          name: 'exportType',
          type: ToolParamType.string,
          required: true,
          description: 'manifest or analytics.',
          allowedValues: ['manifest', 'analytics'],
        ),
        ToolParameterSpec(
          name: 'filename',
          type: ToolParamType.string,
          description: 'Safe file name inside app Exports directory.',
          maxLength: 80,
        ),
      ],
    ),
    ToolSchema(
      name: 'send_external_summary',
      title: 'Send Summary Externally',
      description: 'Prepare an external study summary dispatch (requires approval and cloud consent).',
      riskLevel: ToolRiskLevel.approvalRequired,
      requiresCloudConsent: true,
      parameters: [
        ToolParameterSpec(
          name: 'destinationLabel',
          type: ToolParamType.string,
          required: true,
          description: 'Authorized recipient label (e.g. parent_report or guardian_summary).',
          allowedValues: ['parent_report', 'guardian_summary', 'study_mentor_digest'],
        ),
        ToolParameterSpec(
          name: 'summaryScope',
          type: ToolParamType.string,
          required: true,
          description: 'progress_only or quiz_summary (no raw documents).',
          allowedValues: ['progress_only', 'quiz_summary'],
        ),
      ],
    ),
    ToolSchema(
      name: 'prune_old_action_logs',
      title: 'Prune Old Audit Logs',
      description: 'Delete historical action logs older than a minimum age threshold (requires approval).',
      riskLevel: ToolRiskLevel.approvalRequired,
      parameters: [
        ToolParameterSpec(
          name: 'olderThanDays',
          type: ToolParamType.intValue,
          required: true,
          description: 'Delete audit entries older than this many days (1..3650).',
          minValue: 1,
          maxValue: 3650,
        ),
      ],
    ),
  ];
}
