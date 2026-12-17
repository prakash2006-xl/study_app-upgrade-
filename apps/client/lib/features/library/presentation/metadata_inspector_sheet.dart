import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/filesystem/filesystem_service.dart';
import '../../../core/ingestion/document_ingestion_service.dart';
import '../../../core/ingestion/ingestion_models.dart';
import '../../../core/metadata/metadata_models.dart';
import '../../../core/metadata/metadata_service.dart';
import '../application/document_provider.dart';

Future<void> showLibraryMetadataSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _LibraryMetadataSheet(),
  );
}

Future<void> showDocumentMetadataSheet(BuildContext context, String documentId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _DocumentMetadataSheet(documentId: documentId),
  );
}

class _LibraryMetadataSheet extends ConsumerStatefulWidget {
  const _LibraryMetadataSheet();

  @override
  ConsumerState<_LibraryMetadataSheet> createState() => _LibraryMetadataSheetState();
}

class _LibraryMetadataSheetState extends ConsumerState<_LibraryMetadataSheet> {
  final TextEditingController _searchController = TextEditingController();
  bool _loading = true;
  String? _statusMessage;
  ManifestSyncReport? _syncReport;
  List<DocumentMetadataBundle> _results = const [];
  List<OfflineSearchHit> _contentHits = const [];
  List<IngestionJobRecord> _jobs = const [];
  List<DuplicateDocumentGroup> _duplicates = const [];
  List<StaleDocumentFinding> _stale = const [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final service = await ref.read(metadataServiceProvider.future);
      final ingestion = await ref.read(documentIngestionServiceProvider.future);
      final sync = await service.checkManifestSync();
      final results = await service.searchMetadata(_searchController.text);
      final contentHits = _searchController.text.trim().isNotEmpty
          ? await ingestion.searchOffline(_searchController.text)
          : const <OfflineSearchHit>[];
      final jobs = await ingestion.getAllJobs();
      final duplicates = await service.detectDuplicates();
      final stale = await service.detectStaleMetadata();
      if (!mounted) return;
      setState(() {
        _syncReport = sync;
        _results = results;
        _contentHits = contentHits;
        _jobs = jobs;
        _duplicates = duplicates;
        _stale = stale;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Metadata inspection failed: $e';
        _loading = false;
      });
    }
  }

  Future<void> _rebuildManifest() async {
    setState(() => _loading = true);
    try {
      final service = await ref.read(metadataServiceProvider.future);
      final file = await service.exportManifestSnapshot();
      await _refresh();
      if (!mounted) return;
      setState(() {
        _statusMessage = file != null
            ? 'Manifest rebuilt atomically at LearningOS_Data/manifest.json.'
            : 'Manifest unavailable on this platform.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Manifest rebuild failed: $e';
        _loading = false;
      });
    }
  }

  Future<void> _processPending() async {
    setState(() => _loading = true);
    try {
      final ingestion = await ref.read(documentIngestionServiceProvider.future);
      final processed = await ingestion.reindexAllPending();
      await _refresh();
      if (!mounted) return;
      setState(() {
        _statusMessage = processed > 0
            ? 'Processed and indexed $processed pending document(s).'
            : 'All imported documents are already extracted and indexed.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Batch processing failed: $e';
        _loading = false;
      });
    }
  }

  Future<void> _pickAndImportManifest() async {
    if (kIsWeb) return;
    final List<PlatformFile> picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked.isEmpty || picked.first.path == null) {
      return;
    }

    final rawJson = await File(picked.first.path!).readAsString();
    final service = await ref.read(metadataServiceProvider.future);
    final preview = await service.manifestService.previewManifestImport(rawJson);

    if (!mounted) return;
    if (!preview.validation.isValid) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Manifest Validation Failed'),
          content: SingleChildScrollView(
            child: Text(preview.validation.errors.join('\n')),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      );
      return;
    }

    ManifestConflictStrategy selectedStrategy = ManifestConflictStrategy.mergeNonDestructive;
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Approve Manifest Import'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Subjects: ${preview.incomingSubjects}'),
              Text('Units: ${preview.incomingUnits}'),
              Text('Topics: ${preview.incomingTopics}'),
              Text('Documents: ${preview.incomingDocuments}'),
              Text('Relationships: ${preview.incomingRelationships}'),
              Text('Conflicts with existing IDs: ${preview.conflictingDocuments}'),
              const SizedBox(height: 12),
              RadioGroup<ManifestConflictStrategy>(
                groupValue: selectedStrategy,
                onChanged: (val) {
                  if (val != null) {
                    setDialogState(() => selectedStrategy = val);
                  }
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    RadioListTile<ManifestConflictStrategy>(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('Merge new metadata only (Recommended)'),
                      value: ManifestConflictStrategy.mergeNonDestructive,
                    ),
                    RadioListTile<ManifestConflictStrategy>(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('Update matching entries cleanly'),
                      value: ManifestConflictStrategy.replaceExistingWithApproval,
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Approve Import'),
            ),
          ],
        ),
      ),
    );

    if (approved != true) return;
    final dbFilePath = FilesystemService.dataBasePath != null
        ? '${FilesystemService.dataBasePath}/database.sqlite'
        : null;
    final result = await service.manifestService.importManifest(
      rawJson,
      userApproved: true,
      strategy: selectedStrategy,
      sqliteDbFileForBackup: dbFilePath != null ? File(dbFilePath) : null,
    );

    ref.invalidate(documentNotifierProvider);
    ref.invalidate(folderNotifierProvider);
    await _refresh();
    if (!mounted) return;
    setState(() => _statusMessage = result.message);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FractionallySizedBox(
      heightFactor: 0.88,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.hub_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Knowledge Metadata & Manifest',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh),
                  onPressed: _loading ? null : _refresh,
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            if (_syncReport != null) ...[
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _syncReport!.summary,
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        children: [
                          Text('DB Docs: ${_syncReport!.databaseDocumentCount}'),
                          Text('Topics: ${_syncReport!.databaseTopicCount}'),
                          Text('Jobs: ${_jobs.length}'),
                          Text('Duplicates: ${_duplicates.length}'),
                          Text('Stale: ${_stale.length}'),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _loading ? null : _rebuildManifest,
                            icon: const Icon(Icons.sync, size: 18),
                            label: const Text('Rebuild Manifest'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _loading ? null : _processPending,
                            icon: const Icon(Icons.auto_stories_outlined, size: 18),
                            label: const Text('Process Pending'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _loading ? null : _pickAndImportManifest,
                            icon: const Icon(Icons.file_open, size: 18),
                            label: const Text('Validate & Restore JSON'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_statusMessage != null) ...[
              const SizedBox(height: 6),
              Text(
                _statusMessage!,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search by title, subject, unit, topic, or keyword...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          _refresh();
                        },
                      )
                    : null,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (_) => _refresh(),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _results.isEmpty && _contentHits.isEmpty
                      ? const Center(child: Text('No matching document metadata or passages found.'))
                      : ListView(
                          children: [
                            if (_contentHits.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Text(
                                  'Offline Passage Matches (${_contentHits.length})',
                                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                                ),
                              ),
                              ..._contentHits.map(
                                (hit) => ListTile(
                                  dense: true,
                                  leading: const Icon(Icons.format_quote, size: 20),
                                  title: Text(
                                    '${hit.documentTitle} • p.${hit.pageNumber}${hit.heading != null ? " (${hit.heading})" : ""}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    hit.snippet,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onTap: () => showDocumentMetadataSheet(context, hit.documentId)
                                      .then((_) => _refresh()),
                                ),
                              ),
                              const Divider(),
                            ],
                            ..._results.map((bundle) {
                              final topicsText = bundle.topics.isEmpty
                                  ? 'Unassigned'
                                  : bundle.topics
                                      .map((t) => '${t.subject?.name ?? "Study"} > ${t.topic.name}')
                                      .join(', ');
                              final needsReview =
                                  bundle.latestClassification?.status == 'pending_review';
                              return ListTile(
                                title: Text(
                                  bundle.document.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  '$topicsText • ${bundle.document.indexingStatus}${needsReview ? " (Needs Review)" : ""} • Cloud AI: ${bundle.permissions.allowCloudAi ? "Allowed" : "Blocked"}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => showDocumentMetadataSheet(context, bundle.document.id)
                                    .then((_) => _refresh()),
                              );
                            }),
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DocumentMetadataSheet extends ConsumerStatefulWidget {
  final String documentId;
  const _DocumentMetadataSheet({required this.documentId});

  @override
  ConsumerState<_DocumentMetadataSheet> createState() => _DocumentMetadataSheetState();
}

class _DocumentMetadataSheetState extends ConsumerState<_DocumentMetadataSheet> {
  DocumentMetadataBundle? _bundle;
  IngestionJobRecord? _latestJob;
  int _chunkCount = 0;
  String? _ingestionNotice;
  bool _loading = true;
  final TextEditingController _subjectController = TextEditingController();
  final TextEditingController _unitController = TextEditingController();
  final TextEditingController _topicController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _subjectController.dispose();
    _unitController.dispose();
    _topicController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final service = await ref.read(metadataServiceProvider.future);
    final ingestion = await ref.read(documentIngestionServiceProvider.future);
    final bundle = await service.inspectDocument(widget.documentId);
    final job = await ingestion.getLatestJobForDocument(widget.documentId);
    final chunks = await ingestion.getChunksForDocument(widget.documentId);
    if (!mounted) return;
    setState(() {
      _bundle = bundle;
      _latestJob = job;
      _chunkCount = chunks.length;
      _loading = false;
    });
  }

  Future<void> _reindexDocument() async {
    final doc = _bundle?.document;
    if (doc == null) return;
    setState(() => _loading = true);
    final ingestion = await ref.read(documentIngestionServiceProvider.future);
    final outcome = await ingestion.ingestDocument(
      doc,
      folderNameHint: _bundle?.folderName,
    );
    await _load();
    if (!mounted) return;
    setState(() {
      _ingestionNotice = outcome.success
          ? 'Indexed ${outcome.pagesProcessed} page(s), ${outcome.chunksCreated} chunk(s).${outcome.warnings.isNotEmpty ? " ${outcome.warnings.first}" : ""}'
          : 'Ingestion failed: ${outcome.error}';
    });
  }

  Future<void> _confirmSuggestedTopics() async {
    final bundle = _bundle;
    if (bundle == null || bundle.topics.isEmpty) return;
    final service = await ref.read(metadataServiceProvider.future);
    await service.repository.confirmOrCorrectDocumentTopics(
      documentId: widget.documentId,
      topicIds: bundle.topics.map((t) => t.topic.id).toList(),
    );
    await service.exportManifestSnapshot();
    await _load();
  }

  Future<void> _assignTopic() async {
    final topicName = _topicController.text.trim();
    if (topicName.isEmpty) return;
    final subjectName =
        _subjectController.text.trim().isEmpty ? 'General Study' : _subjectController.text.trim();
    final unitName =
        _unitController.text.trim().isEmpty ? 'Core Unit' : _unitController.text.trim();

    final service = await ref.read(metadataServiceProvider.future);
    final subject = await service.repository.findOrCreateSubject(name: subjectName);
    final unit = await service.repository.findOrCreateUnit(subjectId: subject.id, name: unitName);
    final topic = await service.repository.findOrCreateTopic(name: topicName, unitId: unit.id);

    await service.repository.linkDocumentToTopic(
      documentId: widget.documentId,
      topicId: topic.id,
      confidence: 1.0,
      isUserConfirmed: true,
      source: 'user',
    );
    await service.exportManifestSnapshot();

    _topicController.clear();
    await _load();
  }

  Future<void> _togglePermissions({bool? localAi, bool? cloudAi}) async {
    final current = _bundle?.permissions;
    if (current == null) return;
    final service = await ref.read(metadataServiceProvider.future);
    await service.repository.setDocumentPermissions(
      documentId: widget.documentId,
      allowLocalAi: localAi ?? current.allowLocalAi,
      allowCloudAi: cloudAi ?? current.allowCloudAi,
    );
    await service.exportManifestSnapshot();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FractionallySizedBox(
      heightFactor: 0.85,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _bundle == null
              ? const Center(child: Text('Document metadata not found.'))
              : SingleChildScrollView(
                  padding: EdgeInsets.only(
                    left: 16,
                    right: 16,
                    top: 16,
                    bottom: 16 + MediaQuery.of(context).viewInsets.bottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _bundle!.document.title,
                              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Relative Ref: ${_bundle!.document.relativePath ?? 'Not indexed'}',
                        style: theme.textTheme.bodySmall,
                      ),
                      Text(
                        'SHA-256: ${_bundle!.document.contentHash ?? 'Pending'}',
                        style: theme.textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'Versions: ${_bundle!.versions.length} • Extraction: ${_bundle!.document.extractionStatus} • Index: ${_bundle!.document.indexingStatus} ($_chunkCount chunks)',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (_latestJob != null)
                        Text(
                          'Last Job: ${_latestJob!.state} (${(_latestJob!.progress * 100).round()}%)',
                          style: theme.textTheme.bodySmall,
                        ),
                      if (_ingestionNotice != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          _ingestionNotice!,
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _reindexDocument,
                            icon: const Icon(Icons.auto_stories_outlined, size: 18),
                            label: const Text('Re-Index & Classify'),
                          ),
                          if (_bundle!.topics.any((t) => !t.link.isUserConfirmed))
                            OutlinedButton.icon(
                              onPressed: _confirmSuggestedTopics,
                              icon: const Icon(Icons.verified_outlined, size: 18),
                              label: const Text('Confirm Suggested Topics'),
                            ),
                        ],
                      ),
                      const Divider(height: 24),
                      Text('Topics & Classification', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 8),
                      if (_bundle!.topics.isEmpty)
                        const Text('No topics linked yet.')
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: _bundle!.topics.map((t) {
                            return InputChip(
                              label: Text(
                                '${t.subject?.name ?? "Study"} / ${t.topic.name}'
                                '${t.link.isUserConfirmed ? " ✓" : " (${(t.link.confidence * 100).round()}%)"}',
                              ),
                              onDeleted: () async {
                                final service = await ref.read(metadataServiceProvider.future);
                                await service.repository
                                    .unlinkDocumentFromTopic(widget.documentId, t.topic.id);
                                await service.exportManifestSnapshot();
                                await _load();
                              },
                            );
                          }).toList(),
                        ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _subjectController,
                        decoration: const InputDecoration(
                          labelText: 'Subject (optional)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _unitController,
                        decoration: const InputDecoration(
                          labelText: 'Unit (optional)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _topicController,
                              decoration: const InputDecoration(
                                labelText: 'Topic / Subtopic Name',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: _assignTopic,
                            child: const Text('Assign'),
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      Text('AI Access Permissions', style: theme.textTheme.titleSmall),
                      SwitchListTile(
                        title: const Text('Allow Local AI'),
                        subtitle: const Text('Permits offline retrieval and local tutoring'),
                        value: _bundle!.permissions.allowLocalAi,
                        onChanged: (val) => _togglePermissions(localAi: val),
                      ),
                      SwitchListTile(
                        title: const Text('Allow Cloud AI'),
                        subtitle: const Text('Disabled by default to protect private documents'),
                        value: _bundle!.permissions.allowCloudAi,
                        onChanged: (val) => _togglePermissions(cloudAi: val),
                      ),
                    ],
                  ),
                ),
    );
  }
}
