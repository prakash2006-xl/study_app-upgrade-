import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_preferences.dart';
import '../../../tasks/application/task_provider.dart';
import '../../application/dashboard_provider.dart';

class TopHeader extends ConsumerWidget {
  final String title;
  final String subtitle;

  const TopHeader({
    super.key,
    required this.title,
    required this.subtitle,
  });

  String _timeGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good Morning';
    if (hour < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

  void _showNotificationsSheet(
    BuildContext context,
    int pendingTasksCount,
    int enabledAlarmsCount,
  ) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Study Alerts & Summary',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.task_alt_rounded),
                title: Text('$pendingTasksCount pending task(s)'),
                subtitle: const Text('Tap to open Tasks'),
                onTap: () {
                  Navigator.pop(ctx);
                  context.go('/tasks');
                },
              ),
              ListTile(
                leading: const Icon(Icons.alarm_rounded),
                title: Text('$enabledAlarmsCount active alarm(s)'),
                subtitle: const Text('Tap to manage study alarms'),
                onTap: () {
                  Navigator.pop(ctx);
                  context.go('/alarms');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(appPreferencesProvider);
    final tasksAsync = ref.watch(taskNotifierProvider);
    final alarmsAsync = ref.watch(alarmNotifierProvider);

    final pendingTasks = tasksAsync.valueOrNull?.where((t) => !t.isCompleted).length ?? 0;
    final activeAlarms = alarmsAsync.valueOrNull?.where((a) => a.isEnabled).length ?? 0;
    final alertCount = pendingTasks > 0 || activeAlarms > 0 ? (pendingTasks + activeAlarms) : 0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 14.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 620;
          final leftSection = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.trending_up, color: Theme.of(context).colorScheme.primary, size: 26),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          );

          final rightSection = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  '${_timeGreeting()}, ${prefs.profileName}',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Stack(
                children: [
                  IconButton(
                    tooltip: 'Study Alerts',
                    icon: const Icon(Icons.notifications_outlined, size: 24),
                    onPressed: () =>
                        _showNotificationsSheet(context, pendingTasks, activeAlarms),
                  ),
                  if (alertCount > 0)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Colors.red,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          alertCount > 9 ? '9+' : '$alertCount',
                          style: const TextStyle(
                            fontSize: 10,
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                leftSection,
                const SizedBox(height: 8),
                rightSection,
              ],
            );
          }

          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(child: leftSection),
              rightSection,
            ],
          );
        },
      ),
    );
  }
}
