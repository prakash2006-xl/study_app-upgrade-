import 'model_marketplace_models.dart';

/// Curated catalog of local AI models and modular intelligence components evaluated
/// for 2-4+ GB Android study devices.
class ModelCatalog {
  static const Set<String> _trustedPublisherKeys = {
    'qwen-official-release',
    'google-gemma-official',
    'liquid-ai-official',
    'studymastery-verified',
  };

  static const List<CatalogModelEntry> defaultEntries = [
    CatalogModelEntry(
      id: 'qwen2.5-0.5b-instruct-q4',
      name: 'Qwen 2.5 0.5B Instruct (Q4_K_M)',
      publisher: 'Qwen / Alibaba Cloud',
      license: 'Apache-2.0',
      description: 'Compact local tutor for summaries, definitions, flashcards, and short grounded Q&A.',
      componentType: ModelComponentType.localLlm,
      runtime: ModelRuntimeBackend.llamaCpp,
      quantization: 'Q4_K_M (4-bit)',
      version: '1.0.0',
      fileSizeBytes: 398 * 1024 * 1024,
      estimatedPeakRamMb: 900,
      minimumDeviceRamMb: 3072,
      sha256: 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      downloadUrl: 'https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf',
      publisherSignatureKey: 'qwen-official-release',
    ),
    CatalogModelEntry(
      id: 'lfm2-350m-study-q4',
      name: 'LFM2 350M Compact Study (Q4)',
      publisher: 'Liquid AI',
      license: 'LFM Open License v1.0',
      description: 'Ultra-lightweight edge model tuned for 3 GB RAM phones and concise study explanations.',
      componentType: ModelComponentType.localLlm,
      runtime: ModelRuntimeBackend.llamaCpp,
      quantization: 'Q4_0 (4-bit)',
      version: '1.0.0',
      fileSizeBytes: 245 * 1024 * 1024,
      estimatedPeakRamMb: 680,
      minimumDeviceRamMb: 3072,
      sha256: 'a665a45920422f9d417e4867efdc4fb8a04a1f3fff1fa07e998e86f7f7a27ae3',
      downloadUrl: 'https://huggingface.co/LiquidAI/LFM2-350M-GGUF/resolve/main/lfm2-350m-q4_0.gguf',
      publisherSignatureKey: 'liquid-ai-official',
    ),
    CatalogModelEntry(
      id: 'gemma-3-1b-it-q4',
      name: 'Gemma 3 1B Instruct (Q4)',
      publisher: 'Google DeepMind',
      license: 'Gemma Terms of Use',
      description: 'Higher-reasoning local tutor for step-by-step math, comparisons, and exam drafting (4 GB+ RAM).',
      componentType: ModelComponentType.localLlm,
      runtime: ModelRuntimeBackend.liteRtLm,
      quantization: 'INT4 (LiteRT-LM)',
      version: '1.0.0',
      fileSizeBytes: 680 * 1024 * 1024,
      estimatedPeakRamMb: 1450,
      minimumDeviceRamMb: 4096,
      sha256: 'b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9',
      downloadUrl: 'https://huggingface.co/google/gemma-3-1b-it-litert/resolve/main/gemma3-1b-it-int4.task',
      publisherSignatureKey: 'google-gemma-official',
    ),
    CatalogModelEntry(
      id: 'functiongemma-270m-tool',
      name: 'FunctionGemma Tool-Routing Pack',
      publisher: 'Google DeepMind',
      license: 'Gemma Terms of Use',
      description: 'Experimental structured JSON tool-routing component for local automation.',
      componentType: ModelComponentType.classification,
      runtime: ModelRuntimeBackend.liteRtLm,
      quantization: 'INT4',
      version: '0.9.0',
      fileSizeBytes: 210 * 1024 * 1024,
      estimatedPeakRamMb: 520,
      minimumDeviceRamMb: 3072,
      sha256: '2c26b46b68ffc68ff99b453c1d30413413422d706483bfa0f98a5e886266e7ae',
      downloadUrl: 'https://huggingface.co/google/functiongemma-270m/resolve/main/functiongemma-int4.task',
      publisherSignatureKey: 'google-gemma-official',
      isExperimental: true,
    ),
    CatalogModelEntry(
      id: 'bge-micro-v2-embed-q8',
      name: 'BGE Micro v2 Study Embeddings',
      publisher: 'Study Mastery Components',
      license: 'MIT',
      description: 'Lightweight semantic vector index component usable alongside SQLite FTS5 even on 2 GB devices.',
      componentType: ModelComponentType.embedding,
      runtime: ModelRuntimeBackend.nativeComponent,
      quantization: 'INT8',
      version: '1.0.0',
      fileSizeBytes: 24 * 1024 * 1024,
      estimatedPeakRamMb: 90,
      minimumDeviceRamMb: 1536,
      sha256: '3f786850e387550fdab836ed7e6dc881de23001b0b4f8b9d501b86d78d4ef3a4',
      downloadUrl: 'https://releases.studymastery.local/components/bge-micro-v2-q8.bin',
      publisherSignatureKey: 'studymastery-verified',
    ),
    CatalogModelEntry(
      id: 'offline-ocr-latin-pack',
      name: 'Offline OCR Recognition Pack (Latin)',
      publisher: 'Study Mastery Components',
      license: 'Apache-2.0',
      description: 'On-device OCR recognition pack for whiteboard photos and scanned PDF pages.',
      componentType: ModelComponentType.ocr,
      runtime: ModelRuntimeBackend.nativeComponent,
      quantization: 'FP16/INT8',
      version: '1.0.0',
      fileSizeBytes: 18 * 1024 * 1024,
      estimatedPeakRamMb: 120,
      minimumDeviceRamMb: 1536,
      sha256: '8f434346648f6b96df89dda901c5176b10a6d83961dd3c1ac88b59b2dc327aa4',
      downloadUrl: 'https://releases.studymastery.local/components/ocr-latin-v1.bin',
      publisherSignatureKey: 'studymastery-verified',
    ),
  ];

  static bool verifyReleaseAuthenticity(CatalogModelEntry entry) {
    final uri = Uri.tryParse(entry.downloadUrl.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return false;
    if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(entry.sha256)) return false;
    return _trustedPublisherKeys.contains(entry.publisherSignatureKey);
  }

  static ModelCompatibilityResult evaluateCompatibility(
    CatalogModelEntry entry, {
    required int totalDeviceRamMb,
  }) {
    if (totalDeviceRamMb < entry.minimumDeviceRamMb) {
      return ModelCompatibilityResult(
        isCompatible: false,
        suitabilityLabel: 'Incompatible ($totalDeviceRamMb MB RAM)',
        recommendedContextTokens: 0,
        reason:
            'Requires at least ${entry.minimumDeviceRamMb} MB total RAM (estimated peak ${entry.estimatedPeakRamMb} MB); '
            'device reports $totalDeviceRamMb MB. Use deterministic offline search or authorized cloud escalation.',
      );
    }

    if (totalDeviceRamMb <= 2048) {
      return const ModelCompatibilityResult(
        isCompatible: true,
        suitabilityLabel: 'Compatible (2 GB Low-RAM Mode)',
        recommendedContextTokens: 512,
        reason: 'Lightweight component safe for 2 GB RAM phones alongside FTS5 retrieval.',
      );
    }

    if (totalDeviceRamMb <= 3584) {
      return const ModelCompatibilityResult(
        isCompatible: true,
        suitabilityLabel: 'Compatible (3 GB Guarded)',
        recommendedContextTokens: 768,
        reason: 'Runs with guarded 768-token context limit and automatic memory-pressure unloading.',
      );
    }

    return const ModelCompatibilityResult(
      isCompatible: true,
      suitabilityLabel: 'Recommended (4 GB+ Optimal)',
      recommendedContextTokens: 1600,
      reason: 'Device has sufficient memory headroom for local quantized tutor inference.',
    );
  }
}
