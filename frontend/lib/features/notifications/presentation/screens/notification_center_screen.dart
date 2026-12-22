import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../settings/presentation/providers/reminder_provider.dart';

class NotificationCenterScreen extends ConsumerWidget {
  const NotificationCenterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reminder = ref.watch(reminderProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications & Alerts')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.offline_bolt_outlined, color: AppColors.income),
              title: const Text('Local notifications are enabled'),
              subtitle: const Text('Reminders work on this device without internet access.'),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: SwitchListTile(
              title: const Text('Daily finance reminder'),
              subtitle: Text(reminder.isEnabled ? 'Scheduled for ${reminder.timeFormatted}' : 'Disabled'),
              value: reminder.isEnabled,
              onChanged: (value) => ref.read(reminderProvider.notifier).toggleReminder(value),
            ),
          ),
          if (reminder.isEnabled)
            Card(
              child: ListTile(
                leading: const Icon(Icons.schedule_outlined),
                title: const Text('Reminder time'),
                trailing: TextButton(
                  child: Text(reminder.timeFormatted),
                  onPressed: () async {
                    final time = await showTimePicker(context: context, initialTime: reminder.reminderTime);
                    if (time != null && context.mounted) ref.read(reminderProvider.notifier).setReminderTime(time);
                  },
                ),
              ),
            ),
          const SizedBox(height: 12),
          const Card(
            child: ListTile(
              leading: Icon(Icons.cloud_off_outlined, color: Colors.grey),
              title: Text('Remote push notifications'),
              subtitle: Text('Not configured. No Firebase or push credentials are present.'),
            ),
          ),
          const SizedBox(height: 20),
          Text('Notification inbox', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Card(child: Padding(padding: EdgeInsets.all(20), child: Text('No local notification history is stored. Device reminders are delivered directly by the operating system.'))),
        ],
      ),
    );
  }
}
