import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_learning_os_client/core/database/database_service.dart';
import 'package:personal_learning_os_client/core/database/document_repository.dart';
import 'package:personal_learning_os_client/core/filesystem/filesystem_service.dart';
import 'package:personal_learning_os_client/features/library/application/document_provider.dart';
import 'package:personal_learning_os_client/features/music/data/spotify_service.dart';
import 'package:personal_learning_os_client/features/music/presentation/music_screen.dart';
import 'package:personal_learning_os_client/features/scribble/presentation/scribble_screen.dart';
import 'package:personal_learning_os_client/features/serious_study/presentation/serious_study_screen.dart'
    as serious;
import 'package:personal_learning_os_client/shared/drawing/color_mixer_sheet.dart';
import 'package:personal_learning_os_client/shared/drawing/study_brush.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Library Multi-File & Folder Import Tests', () {
    late Database db;
    late Directory tempRoot;
    late Directory privateDocsRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('study_mastery_src_');
      privateDocsRoot = await Directory.systemTemp.createTemp('study_mastery_app_');

      FilesystemService.appDocDir = privateDocsRoot;
      final base = p.join(privateDocsRoot.path, 'LearningOS_Data');
      FilesystemService.originalPdfsPath = p.join(base, 'Original_PDFs');
      FilesystemService.importedFilesPath = p.join(base, 'Imported_Files');
      FilesystemService.scribblesTempPath = p.join(base, 'Scribbles_Temp');
      FilesystemService.voiceNotesPath = p.join(base, 'Voice_Notes');
      FilesystemService.exportsPath = p.join(base, 'Exports');
      for (final dir in [
        FilesystemService.originalPdfsPath!,
        FilesystemService.importedFilesPath!,
        FilesystemService.scribblesTempPath!,
        FilesystemService.voiceNotesPath!,
        FilesystemService.exportsPath!,
      ]) {
        await Directory(dir).create(recursive: true);
      }

      db = await databaseFactory.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 4,
          singleInstance: false,
          onCreate: (database, version) async {
            await DatabaseService.createSchemaForTesting(database, version);
          },
        ),
      );
      DatabaseService.testDatabase = db;
    });

    tearDown(() async {
      DatabaseService.testDatabase = null;
      await db.close();
      if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
      if (await privateDocsRoot.exists()) await privateDocsRoot.delete(recursive: true);
    });

    test('importMultipleFiles copies files into private storage and skips unsupported', () async {
      final f1 = File(p.join(tempRoot.path, 'notes.txt'))..writeAsStringSync('Hello study');
      final f2 = File(p.join(tempRoot.path, 'chapter1.pdf'))..writeAsBytesSync([0x25, 0x50, 0x44, 0x46]);
      final f3 = File(p.join(tempRoot.path, 'archive.exe'))..writeAsStringSync('ignored');

      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Ensure notifier is initialized
      await container.read(documentNotifierProvider.future);
      final notifier = container.read(documentNotifierProvider.notifier);

      final summary = await notifier.importMultipleFiles([
        (title: 'notes.txt', path: f1.path),
        (title: 'chapter1.pdf', path: f2.path),
        (title: 'archive.exe', path: f3.path),
      ]);

      expect(summary.filesImported, 2);
      expect(summary.filesSkipped, 1);

      final repo = await container.read(documentRepositoryProvider.future);
      final docs = await repo.getAllDocuments();
      expect(docs.length, 2);
      expect(docs.any((d) => d.title == 'notes.txt' && d.filePath.contains('Imported_Files')), isTrue);
      expect(docs.any((d) => d.title == 'chapter1.pdf' && d.filePath.contains('Original_PDFs')), isTrue);
      // Original files remain intact
      expect(await f1.exists(), isTrue);
      expect(await f2.exists(), isTrue);
    });

    test('importDirectoryTree preserves nested subfolders and parent lookups', () async {
      final sub = Directory(p.join(tempRoot.path, 'Physics', 'Mechanics'))..createSync(recursive: true);
      File(p.join(tempRoot.path, 'Physics', 'syllabus.md')).writeAsStringSync('# Physics');
      File(p.join(sub.path, 'kinematics.txt')).writeAsStringSync('v = u + at');
      File(p.join(sub.path, 'ignore.bin')).writeAsStringSync('skip');

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(documentNotifierProvider.future);
      final notifier = container.read(documentNotifierProvider.notifier);

      final summary = await notifier.importDirectoryTree(p.join(tempRoot.path, 'Physics'));

      expect(summary.foldersCreated, 2);
      expect(summary.filesImported, 2);
      expect(summary.filesSkipped, 1);

      final repo = await container.read(documentRepositoryProvider.future);
      final rootFolders = await repo.getFolders();
      expect(rootFolders.length, 1);
      expect(rootFolders.first.name, 'Physics');

      final childFolders = await repo.getFolders(parentId: rootFolders.first.id);
      expect(childFolders.length, 1);
      expect(childFolders.first.name, 'Mechanics');

      final lookedUp = await repo.getFolderById(childFolders.first.id);
      expect(lookedUp?.parentId, rootFolders.first.id);

      final physicsDocs = await repo.getAllDocuments(folderId: rootFolders.first.id);
      final mechDocs = await repo.getAllDocuments(folderId: childFolders.first.id);
      expect(physicsDocs.map((d) => d.title), ['syllabus.md']);
      expect(mechDocs.map((d) => d.title), ['kinematics.txt']);
    });
  });

  group('Spotify Connectivity & Music Screen Tests', () {
    test('Spotify models deserialize Web API payloads safely', () {
      final track = SpotifyTrack.fromJson({
        'id': 'trk_123',
        'name': 'Lo-Fi Focus',
        'uri': 'spotify:track:trk_123',
        'duration_ms': 185000,
        'preview_url': 'https://p.scdn.co/mp3-preview/sample',
        'artists': [
          {'name': 'Study Beats'},
          {'name': 'Calm Mind'},
        ],
        'album': {
          'name': 'Deep Work',
          'images': [
            {'url': 'https://i.scdn.co/image/cover.jpg'},
          ],
        },
        'external_urls': {'spotify': 'https://open.spotify.com/track/trk_123'},
      });

      expect(track.id, 'trk_123');
      expect(track.artist, 'Study Beats, Calm Mind');
      expect(track.album, 'Deep Work');
      expect(track.previewUrl, isNotNull);

      final device = SpotifyDevice.fromJson({
        'id': 'dev_1',
        'name': 'Pixel Tablet',
        'type': 'Tablet',
        'is_active': true,
        'volume_percent': 72,
      });
      expect(device.isActive, isTrue);
      expect(device.volumePercent, 72);
    });

    testWidgets('MusicScreen renders Lo-Fi, Local, and Spotify modes', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: MusicScreen()),
      );
      await tester.pump();

      expect(find.text('Lo-Fi Radio'), findsOneWidget);
      expect(find.text('Local'), findsOneWidget);
      expect(find.text('Spotify'), findsOneWidget);

      await tester.tap(find.text('Spotify'));
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Spotify Connectivity'),
        200,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('Spotify Connectivity'), findsOneWidget);
      expect(find.text('Connect Spotify'), findsOneWidget);
    });
  });

  group('Brush Suite, Color Mixer & Scribble Tests', () {
    test('kBrushCatalog covers all 14 BrushKind entries and mixColors blends correctly', () {
      expect(kBrushCatalog.length, BrushKind.values.length);
      for (final kind in BrushKind.values) {
        expect(brushMetaFor(kind).kind, kind);
      }

      final mid = mixColors(const Color(0xFFFF0000), const Color(0xFF0000FF), 0.5);
      expect((mid.r * 255).round(), inInclusiveRange(126, 129));
      expect((mid.b * 255).round(), inInclusiveRange(126, 129));
    });

    test('SeriousStudy Stroke preserves legacy JSON compatibility and new brush/fill metadata', () {
      const legacyJson =
          '{"points":[{"x":10.0,"y":20.0},{"x":30.0,"y":40.0}],"color":4278190080,"size":4.0,"tool":0}';
      final legacy = serious.Stroke.fromJsonStr(legacyJson);
      expect(legacy.tool, serious.DrawingTool.pen);
      expect(legacy.brushKind, BrushKind.fountainPen);
      expect(legacy.isFilled, isFalse);

      final modern = serious.Stroke(
        points: [PointVector(1, 2), PointVector(10, 20)],
        color: const Color(0xFF22C55E),
        size: 16,
        tool: serious.DrawingTool.pen,
        brushKind: BrushKind.watercolor,
        isFilled: true,
      );
      final roundTrip = serious.Stroke.fromJsonStr(modern.toJsonStr());
      expect(roundTrip.brushKind, BrushKind.watercolor);
      expect(roundTrip.isFilled, isTrue);
      expect(roundTrip.tool, serious.DrawingTool.pen);
    });

    testWidgets('ScribbleScreen opens brush panel and Color Mixer cleanly', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: ScribbleScreen()),
      );
      await tester.pump();

      expect(find.text('Scribble Canvas'), findsOneWidget);
      expect(find.text('Color Mixer'), findsOneWidget);

      await tester.tap(find.text('Fountain Pen').last);
      await tester.pump();

      expect(find.text('Drawing & Coloring Brushes'), findsOneWidget);
      expect(find.text('Watercolor'), findsOneWidget);
      expect(find.text('Crayon'), findsOneWidget);
      expect(find.text('Neon Glow'), findsOneWidget);

      await tester.tap(find.text('Color Mixer'));
      await tester.pumpAndSettle();

      expect(find.text('Color Palette & Mixer'), findsOneWidget);
      expect(find.text('Palettes'), findsOneWidget);
      expect(find.text('Spectrum / RGB'), findsOneWidget);
      expect(find.text('Color Mixer'), findsWidgets);
    });

    testWidgets('showColorMixerDialog returns selected mixed color', (tester) async {
      Color? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await showColorMixerDialog(
                    context: context,
                    initialColor: const Color(0xFF3B82F6),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use Color'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
    });
  });
}
