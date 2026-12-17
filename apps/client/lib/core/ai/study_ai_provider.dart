import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import '../api/ai_gateway_service.dart';
import '../metadata/metadata_repository.dart';
import '../rag/local_rag_engine.dart';
import '../rag/rag_models.dart';
import '../tutor/local_study_tutor.dart';
import '../tutor/tutor_models.dart';
import 'ai_gateway_models.dart';

/// Common contract for all local and cloud AI inference providers.
abstract class StudyAIProvider {
  String get providerId;
  Future<AIResponse> generate(StudyRequest request);
  Future<bool> isAvailable();
  Future<ModelCapabilities> capabilities();
  Future<void> unload();
}

typedef LocalModelRunner = Future<String> Function(StudyRequest request);

/// On-device Study AI provider backed by the offline Local RAG engine and
/// optional downloadable local model runtime adapter (Phase 6).
class LocalModelProvider implements StudyAIProvider {
  final Database _db;
  final LocalRagEngine _ragEngine;
  final LocalStudyTutor _studyTutor;
  LocalModelRunner? _runtimeRunner;
  String? _loadedModelId;

  LocalModelProvider({
    required Database db,
    required LocalRagEngine ragEngine,
    LocalStudyTutor? studyTutor,
    LocalModelRunner? runtimeRunner,
  })  : _db = db,
        _ragEngine = ragEngine,
        _studyTutor = studyTutor ??
            LocalStudyTutor(
              db: db,
              ragEngine: ragEngine,
              metadataRepository: ragEngine.metadataRepository,
            ),
        _runtimeRunner = runtimeRunner;

  @override
  String get providerId => 'local_study_provider';

  void attachRuntimeRunner(String modelId, LocalModelRunner runner) {
    _loadedModelId = modelId;
    _runtimeRunner = runner;
  }

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<ModelCapabilities> capabilities() async {
    final activeRow = await _getActiveRegistryModel();
    return ModelCapabilities(
      providerId: providerId,
      modelId: _loadedModelId ??
          (activeRow?['id'] as String?) ??
          'local-grounded-rag-v1',
      isLocal: true,
      maxContextTokens: 1600,
      supportsStreaming: false,
      supportsOffline: true,
      estimatedRamMb: _runtimeRunner != null ? 900 : 64,
    );
  }

  @override
  Future<AIResponse> generate(StudyRequest request) async {
    final sw = Stopwatch()..start();
    if (request.cancellationToken?.isCancelled == true) {
      return AIResponse(
        requestId: request.requestId,
        providerId: providerId,
        modelId: _loadedModelId ?? 'local-grounded-rag-v1',
        text: '',
        error: 'Request cancelled by user.',
      );
    }

    final caps = await capabilities();

    if (_runtimeRunner == null && request.ragMode != RagAnswerMode.research) {
      final explicitTutorMode = _mapTaskType(request.taskType);
      final tutorResp = await _studyTutor.respond(
        query: request.query,
        explicitMode: explicitTutorMode,
        ragMode: request.ragMode,
        documentId: request.documentId,
        topicId: request.topicId,
      );
      sw.stop();
      return AIResponse(
        requestId: request.requestId,
        providerId: providerId,
        modelId: caps.modelId,
        text: tutorResp.answerText,
        usedCloud: false,
        escalationOffered: tutorResp.offerCloudEscalation,
        promptTokens: (request.promptEnvelope.length / 4).ceil(),
        completionTokens: (tutorResp.answerText.length / 4).ceil(),
        latencyMs: sw.elapsedMilliseconds,
        verifiedCitations: tutorResp.citations,
        warnings: tutorResp.limitationNotice != null ? [tutorResp.limitationNotice!] : const [],
      );
    }

    final RagAnswerResult ragResult = await _ragEngine.answerQuestion(
      query: request.query,
      mode: request.ragMode,
      documentId: request.documentId,
      topicId: request.topicId,
      forCloudAi: false,
      allowExternalResearch: false,
      generator: _runtimeRunner != null
          ? ({
              required query,
              required mode,
              required promptEnvelope,
              required context,
            }) =>
              _runtimeRunner!(request)
          : null,
    );

    sw.stop();
    final promptTokens = (request.promptEnvelope.length / 4).ceil();
    final completionTokens = (ragResult.formattedAnswer.length / 4).ceil();

    return AIResponse(
      requestId: request.requestId,
      providerId: providerId,
      modelId: caps.modelId,
      text: ragResult.formattedAnswer,
      usedCloud: false,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      latencyMs: sw.elapsedMilliseconds,
      verifiedCitations: ragResult.citations,
      warnings: ragResult.warnings,
    );
  }

  @override
  Future<void> unload() async {
    _loadedModelId = null;
    _runtimeRunner = null;
  }

  TutorTaskMode? _mapTaskType(AiTaskType taskType) {
    switch (taskType) {
      case AiTaskType.summarize:
        return TutorTaskMode.chapterSummary;
      case AiTaskType.examAnswer:
        return TutorTaskMode.mediumExamAnswer;
      case AiTaskType.quiz:
        return TutorTaskMode.quiz;
      case AiTaskType.flashcards:
        return TutorTaskMode.flashcards;
      case AiTaskType.mathReasoning:
        return TutorTaskMode.stepByStepMath;
      case AiTaskType.explain:
      case AiTaskType.qa:
      case AiTaskType.research:
        return null;
    }
  }

  Future<Map<String, dynamic>?> _getActiveRegistryModel() async {
    try {
      final rows = await _db.query(
        'model_registry',
        where: 'is_active = 1',
        limit: 1,
      );
      if (rows.isNotEmpty) return rows.first;
    } catch (_) {}
    return null;
  }
}

typedef CloudCredentialReader = Future<String?> Function();

/// Cloud AI provider wrapping the existing [AiGatewayService] backend and optional
/// HTTPS mediated endpoints with explicit consent checks, timeout, retry, and
/// zero hardcoded API keys.
class CloudModelProvider implements StudyAIProvider {
  final AiGatewayService _legacyGatewayService;
  final http.Client _httpClient;
  final CloudCredentialReader? _credentialReader;
  final String _endpointUrl;
  final Duration _timeout;
  final int _maxRetries;

  CloudModelProvider({
    AiGatewayService? legacyGatewayService,
    http.Client? httpClient,
    CloudCredentialReader? credentialReader,
    String endpointUrl = AiGatewayService.baseUrl,
    Duration timeout = const Duration(seconds: 12),
    int maxRetries = 1,
  })  : _legacyGatewayService = legacyGatewayService ?? AiGatewayService(),
        _httpClient = httpClient ?? http.Client(),
        _credentialReader = credentialReader,
        _endpointUrl = endpointUrl,
        _timeout = timeout,
        _maxRetries = maxRetries.clamp(0, 3);

  @override
  String get providerId => 'cloud_gateway_provider';

  /// Validates that external cloud hosts enforce HTTPS (permitting loopback only for local server).
  static bool isEndpointSecure(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) return false;
    if (uri.scheme == 'https') return true;
    final host = uri.host.toLowerCase();
    return uri.scheme == 'http' && (host == '127.0.0.1' || host == 'localhost');
  }

  @override
  Future<bool> isAvailable() async {
    if (!isEndpointSecure(_endpointUrl)) return false;
    try {
      final base = _endpointUrl.replaceAll(RegExp(r'/api/v1/ai/?$'), '');
      final resp = await _httpClient
          .get(Uri.parse('$base/health'))
          .timeout(const Duration(seconds: 2));
      return resp.statusCode >= 200 && resp.statusCode < 500;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<ModelCapabilities> capabilities() async {
    return const ModelCapabilities(
      providerId: 'cloud_gateway_provider',
      modelId: 'cloud-hybrid-mediator',
      isLocal: false,
      maxContextTokens: 8192,
      supportsStreaming: true,
      supportsOffline: false,
      estimatedRamMb: 0,
    );
  }

  @override
  Future<AIResponse> generate(StudyRequest request) async {
    final sw = Stopwatch()..start();

    if (!request.cloudConsentGranted) {
      return AIResponse(
        requestId: request.requestId,
        providerId: providerId,
        modelId: 'cloud-hybrid-mediator',
        text: '',
        usedCloud: false,
        error: 'Cloud transmission blocked: explicit user consent was not granted.',
      );
    }

    if (!isEndpointSecure(_endpointUrl)) {
      return AIResponse(
        requestId: request.requestId,
        providerId: providerId,
        modelId: 'cloud-hybrid-mediator',
        text: '',
        usedCloud: false,
        error: 'Insecure cloud endpoint rejected (HTTPS required for remote endpoints).',
      );
    }

    String? lastError;
    for (int attempt = 0; attempt <= _maxRetries; attempt++) {
      if (request.cancellationToken?.isCancelled == true) {
        return AIResponse(
          requestId: request.requestId,
          providerId: providerId,
          modelId: 'cloud-hybrid-mediator',
          text: '',
          usedCloud: false,
          error: 'Cloud request cancelled.',
        );
      }

      try {
        final String answerText = await _invokeEndpoint(request).timeout(_timeout);
        sw.stop();
        return AIResponse(
          requestId: request.requestId,
          providerId: providerId,
          modelId: 'cloud-hybrid-mediator',
          text: answerText,
          usedCloud: true,
          promptTokens: (request.promptEnvelope.length / 4).ceil(),
          completionTokens: (answerText.length / 4).ceil(),
          latencyMs: sw.elapsedMilliseconds,
        );
      } catch (e) {
        lastError = e.toString();
        if (attempt < _maxRetries) {
          await Future<void>.delayed(Duration(milliseconds: 200 * (attempt + 1)));
        }
      }
    }

    sw.stop();
    return AIResponse(
      requestId: request.requestId,
      providerId: providerId,
      modelId: 'cloud-hybrid-mediator',
      text: '',
      usedCloud: false,
      latencyMs: sw.elapsedMilliseconds,
      error: lastError ?? 'Cloud inference failed.',
    );
  }

  Future<String> _invokeEndpoint(StudyRequest request) async {
    final token = _credentialReader != null ? await _credentialReader() : null;
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (token != null && token.trim().isNotEmpty) 'Authorization': 'Bearer ${token.trim()}',
    };

    // Route through /ask_document when scoped to a document on the existing Study Mastery server.
    if (request.documentId != null && _endpointUrl == AiGatewayService.baseUrl && token == null) {
      final legacyResp = await _legacyGatewayService.askDocument(
        request.documentId!,
        request.promptEnvelope,
      );
      if (legacyResp.startsWith('Error connecting') || legacyResp.startsWith('Error: Server returned')) {
        throw StateError(legacyResp);
      }
      return legacyResp;
    }

    final uri = Uri.parse(
      _endpointUrl.endsWith('/ask_document') ? _endpointUrl : '$_endpointUrl/ask_document',
    );
    final resp = await _httpClient.post(
      uri,
      headers: headers,
      body: jsonEncode({
        'document_id': request.documentId ?? 'global-study-library',
        'query': request.promptEnvelope,
        'task_type': request.taskType.name,
        'max_tokens': request.maxOutputTokens,
      }),
    );

    if (resp.statusCode != 200) {
      throw StateError('Cloud endpoint HTTP ${resp.statusCode}');
    }

    final decoded = jsonDecode(resp.body);
    if (decoded is Map<String, dynamic>) {
      final answer = decoded['answer']?.toString();
      if (answer != null && answer.trim().isNotEmpty) return answer;
    }
    throw const FormatException('Cloud response missing answer field.');
  }

  @override
  Future<void> unload() async {
    // Stateless HTTP provider; nothing heavy loaded in RAM.
  }

  /// Helper wrapping a [Future<AIResponse>] into a chunked stream for streaming UI consumers.
  Stream<String> generateStream(StudyRequest request) async* {
    final resp = await generate(request);
    if (resp.text.isEmpty) return;
    final words = resp.text.split(' ');
    for (int i = 0; i < words.length; i += 6) {
      if (request.cancellationToken?.isCancelled == true) break;
      final end = (i + 6).clamp(0, words.length);
      yield '${words.sublist(i, end).join(' ')} ';
    }
  }
}

/// Keeps provider dependencies explicit cleanly when constructing custom gateways in tests.
typedef MetadataRepositoryProviderRef = MetadataRepository;
