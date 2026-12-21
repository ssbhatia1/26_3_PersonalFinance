import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/settings_provider.dart';

class PreferencesScreen extends ConsumerWidget {
  const PreferencesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Preferences')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _section('General', [
            _dropdown('Date format', state.dateFormat, const {'dd/MM/yyyy': 'DD/MM/YYYY', 'MM/dd/yyyy': 'MM/DD/YYYY', 'yyyy-MM-dd': 'YYYY-MM-DD'}, notifier.setDateFormat),
            _dropdown('Number format', state.numberFormat, const {'decimal': 'Decimal', 'grouped': 'Grouped'}, notifier.setNumberFormat),
            _dropdown('Language', state.language, const {'en': 'English'}, notifier.setLanguage),
            _dropdown('First day of week', '${state.firstDayOfWeek}', const {'1': 'Monday', '7': 'Sunday'}, (v) => notifier.setFirstDayOfWeek(int.parse(v))),
            _dropdown('Financial year starts', '${state.financialYearStartMonth}', {for (var i = 1; i <= 12; i++) '$i': _monthName(i)}, (v) => notifier.setFinancialYearStartMonth(int.parse(v))),
          ]),
          _section('Financial preferences', [
            _dropdown('Decimal precision', '${state.decimalPrecision}', {for (var i = 0; i <= 6; i++) '$i': '$i decimal places'}, (v) => notifier.setDecimalPrecision(int.parse(v))),
            _dropdown('Dashboard view', state.dashboardView, const {'overview': 'Overview', 'cash_flow': 'Cash flow'}, notifier.setDashboardView),
            _dropdown('Transaction view', state.transactionView, const {'list': 'List', 'calendar': 'Calendar'}, notifier.setTransactionView),
            _dropdown('Transaction sorting', state.transactionSort, const {'date_desc': 'Newest first', 'date_asc': 'Oldest first', 'amount_desc': 'Highest amount', 'amount_asc': 'Lowest amount'}, notifier.setTransactionSort),
            const ListTile(title: Text('Display currency'), subtitle: Text('Change display only; stored transaction currencies are never converted.')),
          ]),
          _section('Privacy & security', [
            SwitchListTile(title: const Text('Hide financial amounts'), subtitle: const Text('Hide amounts in supported screens'), value: state.hideAmounts, onChanged: notifier.setHideAmounts),
            SwitchListTile(title: const Text('Confirm destructive actions'), value: state.confirmDestructiveActions, onChanged: notifier.setConfirmDestructiveActions),
          ]),
          _section('Backup preferences', [
            SwitchListTile(title: const Text('Automatic local backup'), subtitle: const Text('Only local backups are supported'), value: state.autoBackupEnabled, onChanged: notifier.setAutoBackupEnabled),
            _dropdown('Backup frequency', state.backupFrequency, const {'manual': 'Manual', 'daily': 'Daily', 'weekly': 'Weekly'}, notifier.setBackupFrequency),
            _dropdown('Retention', '${state.backupRetentionDays}', {for (final v in [1, 5, 10, 30, 100]) '$v': '$v backups'}, (v) => notifier.setBackupRetentionDays(int.parse(v))),
          ]),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> children) => Card(
        margin: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17))),
          ...children,
        ]),
      );

  Widget _dropdown(String title, String value, Map<String, String> values, Future<void> Function(String) onChanged) => ListTile(
        title: Text(title),
        trailing: DropdownButton<String>(value: values.containsKey(value) ? value : values.keys.first, items: values.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(), onChanged: (v) { if (v != null) onChanged(v); }),
      );

  static String _monthName(int month) => const ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'][month - 1];
}
