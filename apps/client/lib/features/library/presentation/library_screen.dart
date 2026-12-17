import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../../../core/database/document_repository.dart';
import '../application/document_provider.dart';
import 'metadata_inspector_sheet.dart';

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  Future<void> _importFiles(BuildContext context, WidgetRef ref) async {
    final List<PlatformFile> results = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: kSupportedLibraryExtensions.toList(),
      allowMultiple: true,
    );

    if (results.isEmpty) return;

    if (kIsWeb) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Document Library is only supported on Desktop and Mobile apps.'),
        ),
      );
      return;
    }

    final validFiles = <({String title, String path})>[];
    for (final file in results) {
      if (file.path != null && file.path!.isNotEmpty) {
        validFiles.add((title: file.name, path: file.path!));
      }
    }

    if (validFiles.isEmpty) return;

    if (validFiles.length == 1) {
      await ref
          .read(documentNotifierProvider.notifier)
          .importDocument(validFiles.first.title, validFiles.first.path);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Imported ${validFiles.first.title}')),
        );
      }
      return;
    }

    final summary = await ref
        .read(documentNotifierProvider.notifier)
        .importMultipleFiles(validFiles);

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${summary.filesImported} file(s)'
            '${summary.filesSkipped > 0 ? ' (${summary.filesSkipped} unsupported skipped)' : ''}.',
          ),
        ),
      );
    }
  }

  Future<void> _importFolder(BuildContext context, WidgetRef ref) async {
    if (kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Folder import is only supported on Desktop and Mobile apps.'),
        ),
      );
      return;
    }

    try {
      final notifier = ref.read(documentNotifierProvider.notifier);
      BatchImportSummary? summary;

      if (Platform.isAndroid) {
        summary = await notifier.importAndroidSafFolder();
      } else {
        final dirPath = await FilePicker.getDirectoryPath(
          dialogTitle: 'Select Study Folder to Import',
        );
        if (dirPath != null && dirPath.isNotEmpty) {
          summary = await notifier.importDirectoryTree(dirPath);
        }
      }

      if (summary == null || !context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${summary.foldersCreated} folder(s) and ${summary.filesImported} file(s)'
            '${summary.filesSkipped > 0 ? ' (${summary.filesSkipped} skipped)' : ''}.',
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Folder import failed: $e')),
      );
    }
  }

  Future<void> _navigateBack(WidgetRef ref, String currentFolderId) async {
    final repo = await ref.read(documentRepositoryProvider.future);
    final current = await repo.getFolderById(currentFolderId);
    ref.read(currentFolderIdProvider.notifier).state = current?.parentId;
  }

  void _openDocument(BuildContext context, Document doc) {
    final ext = p.extension(doc.filePath.isNotEmpty ? doc.filePath : doc.title).toLowerCase();
    if (ext == '.pdf' || ext.isEmpty) {
      context.push('/serious_study', extra: {
        'filePath': doc.filePath,
        'documentId': doc.id,
      });
      return;
    }

    if (ext == '.png' || ext == '.jpg' || ext == '.jpeg' || ext == '.webp') {
      showDialog(
        context: context,
        builder: (ctx) => Dialog(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppBar(
                title: Text(doc.title, overflow: TextOverflow.ellipsis),
                automaticallyImplyLeading: false,
                actions: [
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              Flexible(
                child: InteractiveViewer(
                  child: Image.file(
                    File(doc.filePath),
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Unable to preview image file.'),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      return;
    }

    if (ext == '.txt' || ext == '.md') {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(doc.title),
          content: SizedBox(
            width: 600,
            height: 400,
            child: FutureBuilder<String>(
              future: File(doc.filePath).readAsString(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Text('Could not read file: ${snapshot.error}');
                }
                return SingleChildScrollView(
                  child: SelectableText(snapshot.data ?? ''),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }

    // DOCX / PPTX or other imported study attachments
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(doc.title),
        content: Text(
          'Stored safely in your private Study Library.\n\nPath: ${doc.filePath}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              final uri = Uri.file(doc.filePath);
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            },
            icon: const Icon(Icons.open_in_new),
            label: const Text('Open Externally'),
          ),
        ],
      ),
    );
  }

  void _showCreateFolderDialog(BuildContext context, WidgetRef ref) {
    final textController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create Folder'),
        content: TextField(
          controller: textController,
          decoration: const InputDecoration(hintText: 'Folder Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (textController.text.isNotEmpty) {
                ref.read(folderNotifierProvider.notifier).createFolder(textController.text);
              }
              Navigator.pop(context);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  void _showRenameDocumentDialog(BuildContext context, WidgetRef ref, String id, String currentTitle) {
    final textController = TextEditingController(text: currentTitle);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename Document'),
        content: TextField(
          controller: textController,
          decoration: const InputDecoration(hintText: 'Document Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (textController.text.isNotEmpty) {
                ref.read(documentNotifierProvider.notifier).renameDocument(id, textController.text);
              }
              Navigator.pop(context);
            },
            child: const Text('Rename'),
          ),
        ],
      ),
    );
  }

  void _showImportOptionsSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: const Text('Import Files (Single or Multiple)'),
              subtitle: const Text('PDF, TXT, Markdown, DOCX, PPTX, Images'),
              onTap: () {
                Navigator.pop(ctx);
                _importFiles(context, ref);
              },
            ),
            ListTile(
              leading: const Icon(Icons.drive_folder_upload),
              title: const Text('Import Entire Folder'),
              subtitle: const Text('Preserves subfolders and imports all supported files'),
              onTap: () {
                Navigator.pop(ctx);
                _importFolder(context, ref);
              },
            ),
            ListTile(
              leading: const Icon(Icons.create_new_folder),
              title: const Text('Create Empty Folder'),
              onTap: () {
                Navigator.pop(ctx);
                _showCreateFolderDialog(context, ref);
              },
            ),
          ],
        ),
      ),
    );
  }

  Icon _iconForDocument(Document doc) {
    final ext = p.extension(doc.title).toLowerCase();
    switch (ext) {
      case '.pdf':
        return const Icon(Icons.picture_as_pdf, size: 48, color: Colors.redAccent);
      case '.txt':
      case '.md':
        return const Icon(Icons.description, size: 48, color: Colors.lightBlueAccent);
      case '.docx':
        return const Icon(Icons.article, size: 48, color: Colors.blueAccent);
      case '.pptx':
        return const Icon(Icons.slideshow, size: 48, color: Colors.orangeAccent);
      case '.png':
      case '.jpg':
      case '.jpeg':
      case '.webp':
        return const Icon(Icons.image, size: 48, color: Colors.greenAccent);
      default:
        return const Icon(Icons.insert_drive_file, size: 48, color: Colors.grey);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docsAsync = ref.watch(documentNotifierProvider);
    final foldersAsync = ref.watch(folderNotifierProvider);
    final currentFolderId = ref.watch(currentFolderIdProvider);

    final isLoading = docsAsync.isLoading || foldersAsync.isLoading;
    final folders = foldersAsync.valueOrNull ?? [];
    final docs = docsAsync.valueOrNull ?? [];
    final isEmpty = folders.isEmpty && docs.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Document Library'),
        leading: currentFolderId != null
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => _navigateBack(ref, currentFolderId),
              )
            : null,
        actions: [
          IconButton(
            icon: const Icon(Icons.school_outlined),
            tooltip: 'Learning OS Studio',
            onPressed: () => context.push('/learning_os'),
          ),
          IconButton(
            icon: const Icon(Icons.hub_outlined),
            tooltip: 'Knowledge Metadata & Manifest',
            onPressed: () => showLibraryMetadataSheet(context),
          ),
          IconButton(
            icon: const Icon(Icons.drive_folder_upload),
            tooltip: 'Import Folder',
            onPressed: () => _importFolder(context, ref),
          ),
          IconButton(
            icon: const Icon(Icons.upload_file),
            tooltip: 'Import Multiple Files',
            onPressed: () => _importFiles(context, ref),
          ),
          IconButton(
            icon: const Icon(Icons.create_new_folder),
            tooltip: 'Create Folder',
            onPressed: () => _showCreateFolderDialog(context, ref),
          ),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.library_books, size: 80, color: Colors.grey),
                      const SizedBox(height: 16),
                      const Text('No documents or folders here.', style: TextStyle(fontSize: 18)),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        alignment: WrapAlignment.center,
                        children: [
                          ElevatedButton.icon(
                            onPressed: () => _importFiles(context, ref),
                            icon: const Icon(Icons.upload_file),
                            label: const Text('Import Files'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _importFolder(context, ref),
                            icon: const Icon(Icons.drive_folder_upload),
                            label: const Text('Import Folder'),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 200,
                    childAspectRatio: 0.75,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                  ),
                  itemCount: folders.length + docs.length,
                  itemBuilder: (context, index) {
                    if (index < folders.length) {
                      final folder = folders[index];
                      return Card(
                        clipBehavior: Clip.antiAlias,
                        color: Theme.of(context).colorScheme.surfaceContainerHighest,
                        child: InkWell(
                          onTap: () {
                            ref.read(currentFolderIdProvider.notifier).state = folder.id;
                          },
                          onLongPress: () {
                            ref.read(folderNotifierProvider.notifier).deleteFolder(folder.id);
                          },
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.folder, size: 64, color: Colors.amber),
                              const SizedBox(height: 8),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8.0),
                                child: Text(
                                  folder.name,
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final doc = docs[index - folders.length];
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _openDocument(context, doc),
                        child: Stack(
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: Container(
                                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                    child: _iconForDocument(doc),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(8.0),
                                  child: Text(
                                    doc.title,
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            Positioned(
                              top: 0,
                              right: 0,
                              child: PopupMenuButton<String>(
                                onSelected: (value) {
                                  if (value == 'metadata') {
                                    showDocumentMetadataSheet(context, doc.id);
                                  } else if (value == 'rename') {
                                    _showRenameDocumentDialog(context, ref, doc.id, doc.title);
                                  } else if (value == 'delete') {
                                    ref.read(documentNotifierProvider.notifier).deleteDocument(doc.id);
                                  }
                                },
                                itemBuilder: (context) => [
                                  const PopupMenuItem(
                                    value: 'metadata',
                                    child: Text('Metadata & Topics'),
                                  ),
                                  const PopupMenuItem(
                                    value: 'rename',
                                    child: Text('Rename'),
                                  ),
                                  const PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Delete', style: TextStyle(color: Colors.redAccent)),
                                  ),
                                ],
                                icon: const Icon(Icons.more_vert),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showImportOptionsSheet(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Import'),
      ),
    );
  }
}
