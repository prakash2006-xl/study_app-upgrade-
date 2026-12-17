import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ai/ai_gateway_models.dart';
import '../../../core/ai/study_ai_gateway.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aiConfig = ref.watch(aiGatewayConfigProvider);
    final usageAsync = ref.watch(aiUsageSummaryProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 24)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24.0),
        children: [
          // Profile Section
          Row(
            children: [
              CircleAvatar(
                radius: 40,
                backgroundColor: Theme.of(context).colorScheme.primary,
                child: const Text('K', style: TextStyle(fontSize: 32, color: Colors.white, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 24),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Kavin', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                    SizedBox(height: 4),
                    Text('kavin@example.com', style: TextStyle(color: Colors.grey)),
                  ],
                ),
              ),
              FilledButton(
                onPressed: () {},
                child: const Text('Edit Profile'),
              )
            ],
          ),
          const SizedBox(height: 40),

          _buildSectionHeader('Parental Monitoring & Privacy'),
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.family_restroom_rounded, color: Colors.purpleAccent),
              title: const Text('Family Insights', style: TextStyle(fontWeight: FontWeight.w500)),
              subtitle: const Text('Local parental activity monitoring, screen time & privacy controls', style: TextStyle(fontSize: 12)),
              trailing: const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: () => context.go('/family_insights'),
            ),
          ),
          const SizedBox(height: 24),
          
          _buildSectionHeader('Hybrid AI Gateway & Privacy'),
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
          const SizedBox(height: 24),

          _buildSectionHeader('App Settings'),
          _buildSettingsTile(Icons.dark_mode, 'Dark Mode', true),
          _buildSettingsTile(Icons.notifications, 'Notifications', true),
          _buildSettingsTile(Icons.volume_up, 'Sound Effects', true),
          const SizedBox(height: 24),
          
          _buildSectionHeader('Data & Privacy'),
          _buildSettingsActionTile(Icons.cloud_sync, 'Sync Data', 'Last synced: 2 mins ago'),
          _buildSettingsActionTile(Icons.download, 'Export Data', 'Export to PDF/JSON'),
          _buildSettingsActionTile(Icons.delete_forever, 'Clear App Data', 'Warning: Irreversible', isDestructive: true),
          const SizedBox(height: 24),
          
          _buildSectionHeader('About'),
          _buildSettingsActionTile(Icons.info_outline, 'Version', '1.0.0 (Build 42)'),
          _buildSettingsActionTile(Icons.policy, 'Privacy Policy', ''),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Text(
        title,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey),
      ),
    );
  }

  Widget _buildSettingsTile(IconData icon, String title, bool value) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: SwitchListTile(
        secondary: Icon(icon),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
        value: value,
        onChanged: (val) {},
      ),
    );
  }

  Widget _buildSettingsActionTile(IconData icon, String title, String subtitle, {bool isDestructive = false}) {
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
        onTap: () {},
      ),
    );
  }
}
