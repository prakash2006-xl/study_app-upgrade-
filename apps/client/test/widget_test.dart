import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_learning_os_client/main.dart';
import 'package:personal_learning_os_client/core/database/database_service.dart';
import 'package:personal_learning_os_client/features/tasks/application/task_provider.dart';
import 'package:personal_learning_os_client/core/database/task_repository.dart';
import 'package:personal_learning_os_client/features/library/application/document_provider.dart';
import 'package:personal_learning_os_client/core/database/document_repository.dart';
import 'package:personal_learning_os_client/features/dashboard/application/dashboard_provider.dart';
import 'package:personal_learning_os_client/core/database/dashboard_repository.dart';

class MockTaskNotifier extends AsyncNotifier<List<StudyTask>> implements TaskNotifier {
  @override
  Future<List<StudyTask>> build() async => [];
  @override
  Future<void> addTask(String title, {String category = 'General', String priority = 'Medium'}) async {}
  @override
  Future<void> toggleTaskCompletion(StudyTask task) async {}
  @override
  Future<void> deleteTask(String id) async {}
}

class MockFolderNotifier extends AsyncNotifier<List<Folder>> implements FolderNotifier {
  @override
  Future<List<Folder>> build() async => [];
  @override
  Future<void> createFolder(String name) async {}
  @override
  Future<void> deleteFolder(String id) async {}
}

class MockDocumentNotifier extends AsyncNotifier<List<Document>> implements DocumentNotifier {
  @override
  Future<List<Document>> build() async => [];
  @override
  Future<String> importDocument(String title, String filePath) async => 'mock-id';
  @override
  Future<void> renameDocument(String id, String newTitle) async {}
  @override
  Future<void> moveDocument(String id, String? newFolderId) async {}
  @override
  Future<void> deleteDocument(String id) async {}
}

class MockAlarmNotifier extends AsyncNotifier<List<Alarm>> implements AlarmNotifier {
  @override
  Future<List<Alarm>> build() async => [];
  @override
  Future<void> addAlarm(String label, DateTime time) async {}
  @override
  Future<void> toggleAlarm(Alarm alarm) async {}
  @override
  Future<void> deleteAlarm(String id) async {}
}

class MockStudySessionNotifier extends AsyncNotifier<List<StudySession>> implements StudySessionNotifier {
  @override
  Future<List<StudySession>> build() async => [];
  @override
  Future<void> addStudySession(DateTime startTime, DateTime endTime, int durationSeconds) async {}
}

class MockScheduleItemNotifier extends AsyncNotifier<List<ScheduleItem>> implements ScheduleItemNotifier {
  @override
  Future<List<ScheduleItem>> build() async => [];
  @override
  Future<void> addScheduleItem(String title, DateTime scheduledTime) async {}
  @override
  Future<void> toggleScheduleItem(ScheduleItem item) async {}
  @override
  Future<void> deleteScheduleItem(String id) async {}
}

class MockQuickNoteNotifier extends AsyncNotifier<List<QuickNote>> implements QuickNoteNotifier {
  @override
  Future<List<QuickNote>> build() async => [];
  @override
  Future<void> addQuickNote(String title, String content) async {}
  @override
  Future<void> deleteQuickNote(String id) async {}
}

class MockActivityLogNotifier extends AsyncNotifier<List<ActivityLog>> implements ActivityLogNotifier {
  @override
  Future<List<ActivityLog>> build() async => [];
  @override
  Future<void> logActivity(String description, String iconType) async {}
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database testDb;

  setUp(() async {
    testDb = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: DatabaseService.schemaVersion,
        singleInstance: false,
        onCreate: (db, version) => DatabaseService.createSchemaForTesting(db, version),
      ),
    );
    DatabaseService.testDatabase = testDb;
  });

  tearDown(() async {
    DatabaseService.testDatabase = null;
    await testDb.close();
  });

  testWidgets('App boots and verifies MainShell navigation', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          taskNotifierProvider.overrideWith(() => MockTaskNotifier()),
          folderNotifierProvider.overrideWith(() => MockFolderNotifier()),
          documentNotifierProvider.overrideWith(() => MockDocumentNotifier()),
          alarmNotifierProvider.overrideWith(() => MockAlarmNotifier()),
          studySessionNotifierProvider.overrideWith(() => MockStudySessionNotifier()),
          scheduleItemNotifierProvider.overrideWith(() => MockScheduleItemNotifier()),
          quickNoteNotifierProvider.overrideWith(() => MockQuickNoteNotifier()),
          activityLogNotifierProvider.overrideWith(() => MockActivityLogNotifier()),
        ],
        child: const PersonalLearningOS(),
      ),
    );

    // Pump frames rather than pumpAndSettle because ClockCard & _AlarmManagerWrapper use periodic timers.
    await tester.pump(const Duration(milliseconds: 250));

    // Verify Dashboard is the initial route
    expect(find.text('Growth Dashboard'), findsOneWidget);
    expect(find.text('Add a new study task...'), findsOneWidget);

    // Open drawer on narrow test viewport or find Library tab
    final libraryFinder = find.text('Library');
    if (libraryFinder.evaluate().isEmpty) {
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.text('Library').last);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    // Verify Library Screen is now displayed
    expect(find.text('Document Library'), findsOneWidget);
    expect(find.text('No documents or folders here.'), findsOneWidget);
  });
}
