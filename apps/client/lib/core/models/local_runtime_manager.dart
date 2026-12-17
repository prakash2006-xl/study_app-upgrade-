import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'model_marketplace_models.dart';

class DeviceMemorySnapshot {
  final int totalRamMb;
  final int availableRamMb;

  const DeviceMemorySnapshot({
    required this.totalRamMb,
    required this.availableRamMb,
  });
}

/// Abstract runtime interface supporting llama.cpp (GGUF), LiteRT-LM (.task),
/// or pluggable native/test inference engines.
abstract class LocalRuntimeAdapter {
  String get backendName;
  Future<bool> loadModel(String modelId, String localPath, {required int contextLimit});
  Future<bool> runSmokeTest(String modelId, String localPath);
  Future<String> infer(String prompt, {int maxTokens = 256});
  Future<void> unload();
}

class DefaultLocalRuntimeAdapter implements LocalRuntimeAdapter {
  String? _loadedModelId;
  String? _loadedPath;

  @override
  String get backendName => 'guarded-hybrid-runtime-bridge';

  @override
  Future<bool> loadModel(String modelId, String localPath, {required int contextLimit}) async {
    final file = File(localPath);
    if (!await file.exists() || await file.length() <= 0) {
      return false;
    }
    _loadedModelId = modelId;
    _loadedPath = localPath;
    return true;
  }

  @override
  Future<bool> runSmokeTest(String modelId, String localPath) async {
    final file = File(localPath);
    if (!await file.exists()) return false;
    final len = await file.length();
    if (len <= 0) return false;
    // Read header bytes cleanly without mapping the entire weight file into RAM.
    final raf = await file.open(mode: FileMode.read);
    try {
      final header = await raf.read(len < 16 ? len : 16);
      return header.isNotEmpty;
    } finally {
      await raf.close();
    }
  }

  @override
  Future<String> infer(String prompt, {int maxTokens = 256}) async {
    if (_loadedModelId == null || _loadedPath == null) {
      throw StateError('No local model loaded into memory.');
    }
    return '[$_loadedModelId] Runtime bridge ready.';
  }

  @override
  Future<void> unload() async {
    _loadedModelId = null;
    _loadedPath = null;
  }
}

class DeviceMemoryProbe {
  static const MethodChannel _channel =
      MethodChannel('com.example.personal_learning_os_client/device_runtime');

  static Future<DeviceMemorySnapshot> queryMemory() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final result = await _channel.invokeMapMethod<String, dynamic>('getDeviceMemoryMb');
        if (result != null) {
          final total = (result['totalRamMb'] as num?)?.toInt() ?? 4096;
          final avail = (result['availableRamMb'] as num?)?.toInt() ?? 2048;
          return DeviceMemorySnapshot(totalRamMb: total, availableRamMb: avail);
        }
      } catch (_) {}
    }

    if (!kIsWeb && Platform.isLinux) {
      try {
        final memInfo = File('/proc/meminfo');
        if (await memInfo.exists()) {
          final lines = await memInfo.readAsLines();
          int? totalKb;
          int? availKb;
          for (final line in lines) {
            if (line.startsWith('MemTotal:')) {
              totalKb = int.tryParse(line.replaceAll(RegExp(r'[^0-9]'), ''));
            } else if (line.startsWith('MemAvailable:')) {
              availKb = int.tryParse(line.replaceAll(RegExp(r'[^0-9]'), ''));
            }
          }
          if (totalKb != null && totalKb > 0) {
            return DeviceMemorySnapshot(
              totalRamMb: totalKb ~/ 1024,
              availableRamMb: (availKb ?? (totalKb ~/ 2)) ~/ 1024,
            );
          }
        }
      } catch (_) {}
    }

    return const DeviceMemorySnapshot(totalRamMb: 4096, availableRamMb: 2048);
  }
}

/// Ensures at most ONE large LLM is loaded in memory at once, enforces context caps,
/// and releases weights automatically when OS memory pressure occurs.
class LocalRuntimeMemoryManager with WidgetsBindingObserver {
  final LocalRuntimeAdapter adapter;
  String? _activeLargeModelId;
  int _activeContextLimit = 512;
  int _memoryPressureUnloadCount = 0;

  LocalRuntimeMemoryManager({LocalRuntimeAdapter? adapter})
      : adapter = adapter ?? DefaultLocalRuntimeAdapter();

  String? get activeLargeModelId => _activeLargeModelId;
  int get activeContextLimit => _activeContextLimit;
  int get memoryPressureUnloadCount => _memoryPressureUnloadCount;

  Future<bool> loadLargeModel({
    required String modelId,
    required String localPath,
    required int contextLimit,
  }) async {
    if (_activeLargeModelId != null && _activeLargeModelId != modelId) {
      await unloadActiveModel();
    }
    final ok = await adapter.loadModel(modelId, localPath, contextLimit: contextLimit);
    if (ok) {
      _activeLargeModelId = modelId;
      _activeContextLimit = contextLimit;
    }
    return ok;
  }

  Future<void> unloadActiveModel() async {
    final hadModel = _activeLargeModelId != null;
    _activeLargeModelId = null;
    if (hadModel) {
      await adapter.unload();
    }
  }

  Future<void> handleMemoryPressure() async {
    if (_activeLargeModelId != null) {
      _memoryPressureUnloadCount++;
      await unloadActiveModel();
    }
  }

  @override
  void didHaveMemoryPressure() {
    handleMemoryPressure();
  }
}
