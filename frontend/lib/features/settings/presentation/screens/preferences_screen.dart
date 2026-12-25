import 'package:flutter/material.dart';

class PreferencesScreen extends StatelessWidget {
  const PreferencesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Preferences')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          Card(
            child: ListTile(
              leading: Icon(Icons.palette_outlined),
              title: Text('Theme and display currency'),
              subtitle: Text(
                'These device-local preferences are available on the main Settings screen. Currency display does not convert account balances.',
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: Icon(Icons.notifications_outlined),
              title: Text('Local reminders'),
              subtitle: Text(
                'Daily reminders are managed in Notifications & Alerts and stay on this device.',
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: Icon(Icons.backup_outlined),
              title: Text('Backup'),
              subtitle: Text(
                'Manual local backup and restore are available. Automatic backups are not currently scheduled.',
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: Icon(Icons.tune_outlined),
              title: Text('Other preferences'),
              subtitle: Text(
                'Some previously saved date, number, privacy, and view preferences are retained locally for compatibility, but are not exposed as active controls until their application behavior is implemented.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
