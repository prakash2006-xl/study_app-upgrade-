import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_learning_os_client/core/ai/ai_gateway_models.dart';
import 'package:personal_learning_os_client/core/ai/study_ai_gateway.dart';
import 'package:personal_learning_os_client/core/database/annotation_repository.dart';
import 'package:personal_learning_os_client/core/routing/app_router.dart';
import 'package:personal_learning_os_client/core/theme/app_preferences.dart';
import 'package:personal_learning_os_client/core/theme/theme.dart';
import 'package:personal_learning_os_client/features/dashboard/presentation/widgets/focus_timer.dart';
import 'package:personal_learning_os_client/features/dashboard/presentation/widgets/premium_sidebar.dart';
import 'package:personal_learning_os_client/features/serious_study/application/annotation_provider.dart';
import 'package:personal_learning_os_client/features/serious_study/presentation/serious_study_screen.dart';
import 'package:personal_learning_os_client/features/settings/presentation/settings_screen.dart';
import 'package:personal_learning_os_client/shared/widgets/study_ui.dart';

void main() {
  group('Phase 12 UI/UX & Navigation Quality Tests', () {
    testWidgets('GoRouter renders graceful recovery fallback on unknown route', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final router = container.read(goRouterProvider);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AntigravityTheme.lightTheme,
            darkTheme: AntigravityTheme.darkTheme,
            routerConfig: router,
          ),
        ),
      );

      router.go('/unknown-invalid-route-xyz');
      await tester.pumpAndSettle();

      expect(find.text('Route Not Found'), findsOneWidget);
      expect(find.text('Back to Dashboard'), findsOneWidget);
    });

    testWidgets('SeriousStudyScreen shows recovery UI when PDF file path is missing', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            annotationNotifierProvider.overrideWith(
              () => _EmptyAnnotationNotifier(),
            ),
          ],
          child: const MaterialApp(
            home: SeriousStudyScreen(
              filePath: '/does/not/exist/sample.pdf',
              documentId: 'missing-id',
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Document File Unavailable'), findsOneWidget);
      expect(find.text('Back to Library'), findsOneWidget);
    });

    testWidgets('FocusTimer cycles Pomodoro -> Short Break -> Deep Study presets', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 360,
                child: FocusTimer(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('25:00'), findsOneWidget);
      expect(find.text('Pomodoro'), findsOneWidget);

      await tester.tap(find.byTooltip('Switch timer mode'));
      await tester.pump();
      expect(find.text('05:00'), findsOneWidget);
      expect(find.text('Short Break'), findsOneWidget);

      await tester.tap(find.byTooltip('Switch timer mode'));
      await tester.pump();
      expect(find.text('50:00'), findsOneWidget);
      expect(find.text('Deep Study'), findsOneWidget);
    });

    testWidgets('SettingsScreen updates profile and ThemeMode dynamically without overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      late ProviderContainer container;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            aiUsageSummaryProvider.overrideWith(
              (_) async => const AiUsageSummary(
                todayCloudRequests: 0,
                todayCloudTokens: 0,
                todayLocalRequests: 3,
                totalRecordedRequests: 3,
              ),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              final prefs = ref.watch(appPreferencesProvider);
              return MaterialApp(
                theme: AntigravityTheme.lightTheme,
                darkTheme: AntigravityTheme.darkTheme,
                themeMode: prefs.themeMode,
                home: const SettingsScreen(),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Edit Profile dialog works
      await tester.tap(find.text('Edit Profile'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Prakash');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(container.read(appPreferencesProvider).profileName, 'Prakash');
      expect(find.text('Prakash'), findsOneWidget);

      // Dark Mode switch mutates themeMode
      await tester.scrollUntilVisible(find.text('Dark Mode'), 200);
      await tester.tap(find.text('Dark Mode'));
      await tester.pumpAndSettle();
      expect(
        container.read(appPreferencesProvider).themeMode == ThemeMode.light ||
            container.read(appPreferencesProvider).themeMode == ThemeMode.dark,
        isTrue,
      );
    });

    testWidgets('PremiumSidebar & shared UX state cards render cleanly at compact mobile width', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AntigravityTheme.lightTheme,
            home: Scaffold(
              body: Row(
                children: [
                  PremiumSidebar(
                    selectedIndex: 0,
                    onDestinationSelected: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Study Mastery'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Learning OS'), 150);
      expect(find.text('Learning OS'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Local Models'), 150);
      expect(find.text('Local Models'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('AI Automation'), 150);
      expect(find.text('AI Automation'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AntigravityTheme.darkTheme,
          home: Scaffold(
            body: StudyEmptyState(
              icon: Icons.folder_open,
              title: 'No Study Notes Yet',
              subtitle: 'Import a PDF or Markdown file to begin.',
              actionLabel: 'Import Notes',
              onAction: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('No Study Notes Yet'), findsOneWidget);
      expect(find.text('Import Notes'), findsOneWidget);
    });
  });
}

class _EmptyAnnotationNotifier extends AnnotationNotifier {
  @override
  Future<List<StudyAnnotation>> build(String documentId) async => const [];
}
