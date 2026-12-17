import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/ai_gateway_models.dart';
import '../../../core/models/model_catalog.dart';
import '../../../core/models/model_marketplace_models.dart';
import '../../../core/models/model_marketplace_service.dart';

class ModelManagerScreen extends ConsumerStatefulWidget {
  const ModelManagerScreen({super.key});

  @override
  ConsumerState<ModelManagerScreen> createState() => _ModelManagerScreenState();
}

class _ModelManagerScreenState extends ConsumerState<ModelManagerScreen> {
  final Map<String, ModelDownloadProgress> _progress = {};
  final Map<String, CancellationToken> _cancelTokens = {};
  final Map<String, BenchmarkMetrics> _benchmarks = {};
  int _modelsStorageBytes = 0;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _refreshStorage();
  }

  Future<void> _refreshStorage() async {
    final service = await ref.read(modelMarketplaceServiceProvider.future);
    final bytes = await service.downloadManager.computeModelsStorageBytes();
    if (!mounted) return;
    setState(() => _modelsStorageBytes = bytes);
  }

  Future<void> _startDownload(CatalogModelEntry entry, int deviceRamMb) async {
    final service = await ref.read(modelMarketplaceServiceProvider.future);
    final token = CancellationToken();
    _cancelTokens[entry.id] = token;

    final result = await service.downloadManager.downloadVerifyAndInstall(
      entry: entry,
      deviceRamMb: deviceRamMb,
      cancelToken: token,
      onProgress: (p) {
        if (!mounted) return;
        setState(() => _progress[entry.id] = p);
      },
    );

    if (result.success) {
      await service.installFromVerifiedTempFile(
        entry: entry,
        tempFile: service.downloadManager.installedFileFor(entry.id),
        deviceRamMb: deviceRamMb,
      ).catchError((_) => result);
    }

    ref.invalidate(registryModelsProvider);
    await _refreshStorage();
    if (!mounted) return;
    setState(() {
      _statusMessage = result.success
          ? '${entry.name} downloaded, SHA-256 verified, and installed.'
          : (result.error ?? 'Download failed.');
    });
  }

  Future<void> _activateModel(String modelId, int deviceRamMb) async {
    final service = await ref.read(modelMarketplaceServiceProvider.future);
    final res = await service.activateModel(modelId: modelId, deviceRamMb: deviceRamMb);
    ref.invalidate(registryModelsProvider);
    if (!mounted) return;
    setState(() => _statusMessage = res.message);
  }

  Future<void> _uninstallModel(String modelId) async {
    final service = await ref.read(modelMarketplaceServiceProvider.future);
    await service.uninstallModel(modelId);
    ref.invalidate(registryModelsProvider);
    await _refreshStorage();
    if (!mounted) return;
    setState(() {
      _progress.remove(modelId);
      _statusMessage = 'Model uninstalled. Your documents, notes, and study data are preserved.';
    });
  }

  Future<void> _runBenchmark(CatalogModelEntry entry, int deviceRamMb, String? localPath) async {
    final service = await ref.read(modelMarketplaceServiceProvider.future);
    final metrics = await service.runBenchmark(
      entry: entry,
      deviceRamMb: deviceRamMb,
      localArtifactPath: localPath,
    );
    if (!mounted) return;
    setState(() {
      _benchmarks[entry.id] = metrics;
      _statusMessage = '${entry.name}: ${metrics.deviceSuitability}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final memAsync = ref.watch(deviceMemorySnapshotProvider);
    final registryAsync = ref.watch(registryModelsProvider);

    final totalRamMb = memAsync.valueOrNull?.totalRamMb ?? 4096;
    final availRamMb = memAsync.valueOrNull?.availableRamMb ?? 2048;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Local Models & Benchmark Centre'),
        actions: [
          IconButton(
            tooltip: 'Refresh Storage & Registry',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(registryModelsProvider);
              ref.invalidate(deviceMemorySnapshotProvider);
              _refreshStorage();
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Device Memory & Isolated Model Storage',
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      Text('Total RAM: $totalRamMb MB'),
                      Text('Available RAM: $availRamMb MB'),
                      Text('Models Storage: ${(_modelsStorageBytes / (1024 * 1024)).toStringAsFixed(1)} MB'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Models are stored in LearningOS_Data/Models/ separately from study materials. Installing or removing models never deletes documents or progress.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _statusMessage!,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Available Models & Components',
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          registryAsync.when(
            loading: () => const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
            error: (e, _) => Text('Failed to load model registry: $e'),
            data: (registryRecords) {
              final byId = {for (final r in registryRecords) r.id: r};
              return Column(
                children: ModelCatalog.defaultEntries.map((entry) {
                  final rec = byId[entry.id];
                  final compat = ModelCatalog.evaluateCompatibility(entry, totalDeviceRamMb: totalRamMb);
                  final progress = _progress[entry.id];
                  final bench = _benchmarks[entry.id];
                  final isInstalled = rec?.status == 'installed';
                  final isActive = rec?.isActive == true;

                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  entry.name,
                                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                                ),
                              ),
                              if (isActive)
                                const Chip(
                                  label: Text('Active'),
                                  visualDensity: VisualDensity.compact,
                                )
                              else if (isInstalled)
                                const Chip(
                                  label: Text('Installed'),
                                  visualDensity: VisualDensity.compact,
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(entry.description, style: theme.textTheme.bodySmall),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            children: [
                              Text('${entry.publisher} • ${entry.license}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                              Text('${(entry.fileSizeBytes / (1024 * 1024)).round()} MB • ${entry.runtimeKey}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                              Text(
                                compat.suitabilityLabel,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: compat.isCompatible ? Colors.green : Colors.orangeAccent,
                                ),
                              ),
                            ],
                          ),
                          if (progress != null &&
                              (progress.state == DownloadTaskState.downloading ||
                                  progress.state == DownloadTaskState.verifying ||
                                  progress.state == DownloadTaskState.testing)) ...[
                            const SizedBox(height: 8),
                            LinearProgressIndicator(value: progress.fraction > 0 ? progress.fraction : null),
                            const SizedBox(height: 4),
                            Text('${progress.state.name} (${(progress.fraction * 100).round()}%)', style: const TextStyle(fontSize: 11)),
                          ],
                          if (bench != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Benchmark: ${bench.loadTimeMs}ms load • Peak ~${bench.estimatedPeakRamMb}MB • ${bench.educationalQualityNote}',
                              style: const TextStyle(fontSize: 11, color: Colors.lightBlueAccent),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (!isInstalled)
                                FilledButton.tonalIcon(
                                  onPressed: compat.isCompatible ? () => _startDownload(entry, totalRamMb) : null,
                                  icon: const Icon(Icons.download, size: 16),
                                  label: const Text('Download'),
                                ),
                              if (progress?.state == DownloadTaskState.downloading)
                                OutlinedButton(
                                  onPressed: () => _cancelTokens[entry.id]?.cancel(),
                                  child: const Text('Pause / Cancel'),
                                ),
                              if (isInstalled && !isActive)
                                FilledButton.icon(
                                  onPressed: compat.isCompatible ? () => _activateModel(entry.id, totalRamMb) : null,
                                  icon: const Icon(Icons.play_arrow, size: 16),
                                  label: const Text('Activate'),
                                ),
                              if (isInstalled)
                                OutlinedButton.icon(
                                  onPressed: () => _uninstallModel(entry.id),
                                  icon: const Icon(Icons.delete_outline, size: 16),
                                  label: const Text('Uninstall'),
                                ),
                              OutlinedButton.icon(
                                onPressed: () => _runBenchmark(entry, totalRamMb, rec?.localPath),
                                icon: const Icon(Icons.speed, size: 16),
                                label: const Text('Benchmark'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}
