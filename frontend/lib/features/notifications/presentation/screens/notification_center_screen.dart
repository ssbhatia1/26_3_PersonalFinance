import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../automation_rules/presentation/providers/automation_provider.dart';
import '../../../settings/presentation/providers/reminder_provider.dart';

class NotificationCenterScreen extends ConsumerWidget {
  const NotificationCenterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reminder = ref.watch(reminderProvider);
    final automation = ref.watch(automationRulesProvider);
    final automationNotifier = ref.read(automationRulesProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications & Alerts')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.offline_bolt_outlined,
                color: AppColors.income,
              ),
              title: const Text('Local notification delivery'),
              subtitle: const Text(
                'Reminders work on this device without internet access.',
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: SwitchListTile(
              title: const Text('Daily finance reminder'),
              subtitle: Text(
                reminder.errorMessage ??
                    (reminder.isEnabled
                        ? 'Scheduled for ${reminder.timeFormatted}'
                        : 'Disabled'),
              ),
              value: reminder.isEnabled,
              onChanged: reminder.isSaving || reminder.isInitializing
                  ? null
                  : (value) => ref
                        .read(reminderProvider.notifier)
                        .toggleReminder(value),
            ),
          ),
          if (reminder.isEnabled)
            Card(
              child: ListTile(
                leading: const Icon(Icons.schedule_outlined),
                title: const Text('Reminder time'),
                trailing: TextButton(
                  onPressed: reminder.isSaving
                      ? null
                      : () async {
                          final time = await showTimePicker(
                            context: context,
                            initialTime: reminder.reminderTime,
                          );
                          if (time != null && context.mounted) {
                            ref
                                .read(reminderProvider.notifier)
                                .setReminderTime(time);
                          }
                        },
                  child: Text(reminder.timeFormatted),
                ),
              ),
            ),
          const SizedBox(height: 12),
          const Card(
            child: ListTile(
              leading: Icon(Icons.cloud_off_outlined, color: Colors.grey),
              title: Text('Remote push notifications'),
              subtitle: Text(
                'Not configured. No Firebase or push credentials are present.',
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Notification inbox',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (automation.notifications.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'No local automation notifications yet. Run rules from Automation & Rules to generate alerts.',
                ),
              ),
            )
          else
            for (final item in automation.notifications)
              Card(
                child: ListTile(
                  leading: Icon(
                    item.isRead
                        ? Icons.notifications_none_rounded
                        : Icons.notifications_active_rounded,
                    color: item.isRead ? Colors.grey : AppColors.income,
                  ),
                  title: Text(
                    item.title,
                    style: TextStyle(
                      fontWeight:
                          item.isRead ? FontWeight.normal : FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    '${item.body}\n${item.createdAt.toIso8601String().substring(0, 19)}',
                  ),
                  isThreeLine: true,
                  trailing: item.isRead
                      ? null
                      : TextButton(
                          onPressed: () =>
                              automationNotifier.markNotificationRead(item.id),
                          child: const Text('Mark read'),
                        ),
                ),
              ),
        ],
      ),
    );
  }
}
