enum ModelComponentType {
  localLlm,
  embedding,
  ocr,
  classification,
  speechToText,
  tts,
  languagePack,
}

enum ModelRuntimeBackend {
  llamaCpp,
  liteRtLm,
  nativeComponent,
}

enum DownloadTaskState {
  idle,
  downloading,
  paused,
  verifying,
  testing,
  installed,
  failed,
  cancelled,
}

class ModelCompatibilityResult {
  final bool isCompatible;
  final String suitabilityLabel;
  final int recommendedContextTokens;
  final String reason;

  const ModelCompatibilityResult({
    required this.isCompatible,
    required this.suitabilityLabel,
    required this.recommendedContextTokens,
    required this.reason,
  });
}

class CatalogModelEntry {
  final String id;
  final String name;
  final String publisher;
  final String license;
  final String description;
  final ModelComponentType componentType;
  final ModelRuntimeBackend runtime;
  final String quantization;
  final String version;
  final int fileSizeBytes;
  final int estimatedPeakRamMb;
  final int minimumDeviceRamMb;
  final String sha256;
  final String downloadUrl;
  final String publisherSignatureKey;
  final bool isExperimental;

  const CatalogModelEntry({
    required this.id,
    required this.name,
    required this.publisher,
    required this.license,
    required this.description,
    required this.componentType,
    required this.runtime,
    required this.quantization,
    required this.version,
    required this.fileSizeBytes,
    required this.estimatedPeakRamMb,
    required this.minimumDeviceRamMb,
    required this.sha256,
    required this.downloadUrl,
    required this.publisherSignatureKey,
    this.isExperimental = false,
  });

  String get taskTypeKey => componentType.name;
  String get runtimeKey => runtime.name;
}

class InstalledModelRecord {
  final String id;
  final String name;
  final String provider;
  final String taskType;
  final String? runtime;
  final String? quantization;
  final int fileSizeBytes;
  final String? sha256;
  final String? localPath;
  final String status;
  final bool isActive;
  final DateTime? installedAt;

  const InstalledModelRecord({
    required this.id,
    required this.name,
    required this.provider,
    required this.taskType,
    this.runtime,
    this.quantization,
    required this.fileSizeBytes,
    this.sha256,
    this.localPath,
    required this.status,
    required this.isActive,
    this.installedAt,
  });

  factory InstalledModelRecord.fromMap(Map<String, dynamic> map) {
    return InstalledModelRecord(
      id: map['id'] as String,
      name: map['name'] as String,
      provider: map['provider'] as String,
      taskType: map['task_type'] as String,
      runtime: map['runtime'] as String?,
      quantization: map['quantization'] as String?,
      fileSizeBytes: (map['file_size_bytes'] as int?) ?? 0,
      sha256: map['sha256'] as String?,
      localPath: map['local_path'] as String?,
      status: (map['status'] as String?) ?? 'available',
      isActive: ((map['is_active'] as int?) ?? 0) == 1,
      installedAt: map['installed_at'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['installed_at'] as int)
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'provider': provider,
      'task_type': taskType,
      'runtime': runtime,
      'quantization': quantization,
      'file_size_bytes': fileSizeBytes,
      'sha256': sha256,
      'local_path': localPath,
      'status': status,
      'is_active': isActive ? 1 : 0,
      'installed_at': installedAt?.millisecondsSinceEpoch,
    };
  }
}

class ModelDownloadProgress {
  final String modelId;
  final int bytesReceived;
  final int totalBytes;
  final DownloadTaskState state;
  final String? error;

  const ModelDownloadProgress({
    required this.modelId,
    required this.bytesReceived,
    required this.totalBytes,
    required this.state,
    this.error,
  });

  double get fraction => totalBytes > 0 ? (bytesReceived / totalBytes).clamp(0.0, 1.0) : 0.0;
}

class BenchmarkMetrics {
  final String modelId;
  final String runtime;
  final int loadTimeMs;
  final double tokensPerSecond;
  final int estimatedPeakRamMb;
  final bool stabilityPassed;
  final String educationalQualityNote;
  final String deviceSuitability;
  final DateTime recordedAt;

  const BenchmarkMetrics({
    required this.modelId,
    required this.runtime,
    required this.loadTimeMs,
    required this.tokensPerSecond,
    required this.estimatedPeakRamMb,
    required this.stabilityPassed,
    required this.educationalQualityNote,
    required this.deviceSuitability,
    required this.recordedAt,
  });
}
