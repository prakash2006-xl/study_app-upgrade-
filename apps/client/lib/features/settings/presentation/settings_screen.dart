import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ai/ai_gateway_models.dart';
import '../../../core/ai/study_ai_gateway.dart';
import '../../../core/automation/automation_audit_logger.dart';
import '../../../core/metadata/metadata_service.dart';
import '../../../core/theme/app_preferences.dart';
import '../../../shared/widgets/study_ui.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _showEditProfileDialog(
    BuildContext context,
    WidgetRef ref,
    AppUiPreferences prefs,
  ) async {
    final nameController = TextEditingController(text: prefs.profileName);
    final emailController = TextEditingController(text: prefs.profileEmail);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Learner Profile'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: 'Display Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: emailController,
              decoration: const InputDecoration(labelText: 'Email Address'),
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
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved == true) {
      ref.read(appPreferencesProvider.notifier).updateProfile(
            name: nameController.text,
            email: emailController.text,
          );
    }
  }

  Future<void> _syncLocalManifest(BuildContext context, WidgetRef ref) async {
    try {
      final metaService = await ref.read(metadataServiceProvider.future);
      await metaService.exportManifestSnapshot();
      ref.read(appPreferencesProvider.notifier).markManifestSynced();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Local Knowledge Manifest synced & verified.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Manifest sync failed: $e')),
        );
      }
    }
  }

  Future<void> _confirmClearTransientLogs(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear Automation Audit History?'),
        content: const Text(
          'This removes historical automation log entries older than now while preserving all imported documents, quizzes, flashcards, notes, and revision plans.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear Audit History'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        final logger = await ref.read(automationAuditLoggerProvider.future);
        final count = await logger.pruneOlderThan(DateTime.now().add(const Duration(seconds: 1)));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Cleared $count historical audit log entries safely.')),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not clear logs: $e')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aiConfig = ref.watch(aiGatewayConfigProvider);
    final usageAsync = ref.watch(aiUsageSummaryProvider);
    final prefs = ref.watch(appPreferencesProvider);
    final isDark = prefs.themeMode == ThemeMode.dark ||
        (prefs.themeMode == ThemeMode.system &&
            Theme.of(context).brightness == Brightness.dark);

    final syncLabel = prefs.lastManifestSyncAt == null
        ? 'Local SQLite + JSON snapshot'
        : 'Synced at ${prefs.lastManifestSyncAt!.hour.toString().padLeft(2, '0')}:${prefs.lastManifestSyncAt!.minute.toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          // Profile Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    child: Text(
                      prefs.initials,
                      style: const TextStyle(
                        fontSize: 20,
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          prefs.profileName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          prefs.profileEmail,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => _showEditProfileDialog(context, ref, prefs),
                    child: const Text('Edit Profile'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),

          const StudySectionHeader(title: 'Parental Monitoring & Privacy'),
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.family_restroom_rounded, color: Colors.purpleAccent),
              title: const Text('Family Insights', style: TextStyle(fontWeight: FontWeight.w500)),
              subtitle: const Text(
                'Local parental activity monitoring, screen time & privacy controls',
                style: TextStyle(fontSize: 12),
              ),
              trailing: const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: () => context.go('/family_insights'),
            ),
          ),
          const SizedBox(height: 16),

          const StudySectionHeader(title: 'Hybrid AI Gateway & Privacy'),
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('AI Routing Mode', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Offline First'),
                        selected: aiConfig.mode == HybridAiMode.offlineFirst,
                        onSelected: (_) => ref.read(aiGatewayConfigProvider.notifier).update(
                              (s) => s.copyWith(mode: HybridAiMode.offlineFirst),
                            ),
                      ),
                      ChoiceChip(
                        label: const Text('Balanced'),
                        selected: aiConfig.mode == HybridAiMode.balanced,
                        onSelected: (_) => ref.read(aiGatewayConfigProvider.notifier).update(
                              (s) => s.copyWith(mode: HybridAiMode.balanced),
                            ),
                      ),
                      ChoiceChip(
                        label: const Text('Advanced'),
                        selected: aiConfig.mode == HybridAiMode.advanced,
                        onSelected: (_) => ref.read(aiGatewayConfigProvider.notifier).update(
                              (s) => s.copyWith(mode: HybridAiMode.advanced),
                            ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Allow Cloud Escalation'),
                    subtitle: const Text(
                      'Required before sending cloud-permitted study passages; disabled by default.',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: aiConfig.cloudConsentGranted,
                    onChanged: (val) => ref.read(aiGatewayConfigProvider.notifier).update(
                          (s) => s.copyWith(cloudConsentGranted: val),
                        ),
                  ),
                  usageAsync.when(
                    data: (usage) => Text(
                      'Today Usage: ${usage.todayLocalRequests} local • ${usage.todayCloudRequests}/${aiConfig.dailyCloudRequestBudget} cloud (${usage.todayCloudTokens}/${aiConfig.dailyCloudTokenBudget} tokens)',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    loading: () => const Text('Loading usage stats...', style: TextStyle(fontSize: 12)),
                    error: (_, _) => const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.memory_rounded, color: Colors.tealAccent),
              title: const Text('Local Models & Benchmark Centre', style: TextStyle(fontWeight: FontWeight.w500)),
              subtitle: const Text('Browse offline models, check 2–4 GB RAM fit, and verify downloads', style: TextStyle(fontSize: 12)),
              trailing: const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: () => context.push('/models'),
            ),
          ),
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.school_rounded, color: Colors.amberAccent),
              title: const Text('Learning OS Studio', style: TextStyle(fontWeight: FontWeight.w500)),
              subtitle: const Text('Exam answers, offline quizzes, SM-2 flashcards, revision & concept maps', style: TextStyle(fontSize: 12)),
              trailing: const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: () => context.push('/learning_os'),
            ),
          ),
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.verified_user_rounded, color: Colors.lightBlueAccent),
              title: const Text('AI Automation & Audit Log', style: TextStyle(fontWeight: FontWeight.w500)),
              subtitle: const Text('Tool registry, explicit approval gates & verified action audit trail', style: TextStyle(fontSize: 12)),
              trailing: const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: () => context.push('/automation'),
            ),
          ),
          const SizedBox(height: 16),

          const StudySectionHeader(title: 'App Settings'),
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: SwitchListTile(
              secondary: const Icon(Icons.dark_mode),
              title: const Text('Dark Mode', style: TextStyle(fontWeight: FontWeight.w500)),
              value: isDark,
              onChanged: (val) => ref
                  .read(appPreferencesProvider.notifier)
                  .setThemeMode(val ? ThemeMode.dark : ThemeMode.light),
            ),
          ),
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: SwitchListTile(
              secondary: const Icon(Icons.notifications),
              title: const Text('Notifications', style: TextStyle(fontWeight: FontWeight.w500)),
              value: prefs.notificationsEnabled,
              onChanged: (val) =>
                  ref.read(appPreferencesProvider.notifier).setNotifications(val),
            ),
          ),
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: SwitchListTile(
              secondary: const Icon(Icons.volume_up),
              title: const Text('Sound Effects', style: TextStyle(fontWeight: FontWeight.w500)),
              value: prefs.soundEffectsEnabled,
              onChanged: (val) =>
                  ref.read(appPreferencesProvider.notifier).setSoundEffects(val),
            ),
          ),
          const SizedBox(height: 16),

          const StudySectionHeader(title: 'Data & Privacy'),
          _buildActionTile(
            icon: Icons.cloud_sync,
            title: 'Sync Knowledge Manifest',
            subtitle: syncLabel,
            onTap: () => _syncLocalManifest(context, ref),
          ),
          _buildActionTile(
            icon: Icons.download,
            title: 'Export Data Snapshot',
            subtitle: 'Export manifest or analytics in AI Automation Center',
            onTap: () => context.push('/automation'),
          ),
          _buildActionTile(
            icon: Icons.delete_sweep_outlined,
            title: 'Clear Historical Audit Logs',
            subtitle: 'Safely prune action logs while keeping all study materials',
            isDestructive: true,
            onTap: () => _confirmClearTransientLogs(context, ref),
          ),
          const SizedBox(height: 16),

          const StudySectionHeader(title: 'About'),
          _buildActionTile(
            icon: Icons.info_outline,
            title: 'Version',
            subtitle: 'Study Mastery 1.0.0 (Local-First Learning OS)',
            onTap: () {
              showAboutDialog(
                context: context,
                applicationName: 'Study Mastery',
                applicationVersion: '1.0.0',
                children: const [
                  Text('Local-first Personal AI Learning OS powered by Flutter, SQLite, Local RAG, and Hybrid AI.'),
                ],
              );
            },
          ),
          _buildActionTile(
            icon: Icons.policy,
            title: 'Privacy Policy',
            subtitle: 'Local-first storage & explicit cloud consent',
            onTap: () {
              showDialog(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Local-First Privacy Policy'),
                  content: const Text(
                    'All imported documents, notes, quiz history, and metadata stay in app-private storage on your device. Cloud escalation and external exports only occur with explicit user permission.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildActionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool isDestructive = false,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(icon, color: isDestructive ? Colors.redAccent : null),
        title: Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w500,
            color: isDestructive ? Colors.redAccent : null,
          ),
        ),
        subtitle: subtitle.isNotEmpty ? Text(subtitle, style: const TextStyle(fontSize: 12)) : null,
        trailing: const Icon(Icons.chevron_right, color: Colors.grey),
        onTap: onTap,
      ),
    );
  }
}
