import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/automation_rule.dart';
import '../providers/automation_provider.dart';

class AutomationRulesScreen extends ConsumerWidget {
  const AutomationRulesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(automationRulesProvider);
    final notifier = ref.read(automationRulesProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Automation & Rules'),
        actions: [
          IconButton(
            tooltip: 'Run Rules Now',
            icon: const Icon(Icons.play_arrow_rounded),
            onPressed: state.isLoading ? null : notifier.runRulesNow,
          ),
          IconButton(
            tooltip: 'Create Rule',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _showCreateDialog(context, notifier),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: notifier.refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(Icons.info_outline_rounded),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Rules run deterministically on demand inside the app with '
                        'duplicate-execution protection. Background execution while '
                        'the app is terminated is not enabled.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (state.lastRun != null) ...[
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.check_circle_outline_rounded),
                  title: const Text('Last Execution Summary'),
                  subtitle: Text(
                    'Rules evaluated: ${state.lastRun!.evaluatedRules} • '
                    'Succeeded: ${state.lastRun!.succeededCount} • '
                    'Skipped (dedup): ${state.lastRun!.skippedCount} • '
                    'Failed: ${state.lastRun!.failedCount}',
                  ),
                ),
              ),
            ],
            if (state.error != null) ...[
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    state.error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            const Text(
              'Configured Rules',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (state.rules.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No rules configured yet. Tap + to add a deterministic rule.',
                  ),
                ),
              )
            else
              for (final rule in state.rules)
                Card(
                  child: ListTile(
                    title: Text(rule.name),
                    subtitle: Text(
                      '${AutomationTriggerTypes.label(rule.triggerType)} → '
                      '${AutomationActionTypes.label(rule.actionType)} • '
                      'Priority ${rule.priority}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch(
                          value: rule.enabled,
                          onChanged: (v) => notifier.toggleRule(rule.id, v),
                        ),
                        IconButton(
                          tooltip: 'Delete rule',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () => notifier.deleteRule(rule.id),
                        ),
                      ],
                    ),
                  ),
                ),
            const SizedBox(height: 16),
            const Text(
              'Execution History',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (state.executions.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No executions recorded yet.'),
                ),
              )
            else
              for (final exec in state.executions.take(25))
                Card(
                  child: ListTile(
                    leading: Icon(
                      exec.status == 'succeeded'
                          ? Icons.check_circle_outline
                          : exec.status == 'failed'
                              ? Icons.error_outline
                              : Icons.skip_next_outlined,
                    ),
                    title: Text(exec.summary),
                    subtitle: Text(
                      '${exec.status.toUpperCase()} • '
                      '${exec.executedAt.toIso8601String().substring(0, 19)}'
                      '${exec.errorMessage != null ? '\n${exec.errorMessage}' : ''}',
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreateDialog(
    BuildContext context,
    AutomationRulesNotifier notifier,
  ) async {
    final nameCtrl = TextEditingController();
    final matchCtrl = TextEditingController();
    final titleCtrl = TextEditingController(text: 'Automation Alert');
    final thresholdCtrl = TextEditingController(text: '80');
    final daysCtrl = TextEditingController(text: '3');
    final priorityCtrl = TextEditingController(text: '100');
    String triggerType = AutomationTriggerTypes.budgetThreshold;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Create Automation Rule'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Rule name'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: triggerType,
                  decoration: const InputDecoration(labelText: 'Trigger'),
                  items: AutomationTriggerTypes.all
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(AutomationTriggerTypes.label(t)),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => triggerType = v);
                  },
                ),
                const SizedBox(height: 8),
                if (triggerType == AutomationTriggerTypes.budgetThreshold)
                  TextField(
                    controller: thresholdCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Threshold percent (1-500)',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                if (triggerType == AutomationTriggerTypes.billDue)
                  TextField(
                    controller: daysCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Days before due (0-90)',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                if (triggerType == AutomationTriggerTypes.transactionCreated)
                  TextField(
                    controller: matchCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Description contains',
                    ),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Notification title',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: priorityCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Priority (lower runs first)',
                  ),
                  keyboardType: TextInputType.number,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || nameCtrl.text.trim().isEmpty) return;
    final condition = switch (triggerType) {
      AutomationTriggerTypes.budgetThreshold => {
        'thresholdPercent': double.tryParse(thresholdCtrl.text) ?? 80,
      },
      AutomationTriggerTypes.billDue => {
        'daysBeforeDue': int.tryParse(daysCtrl.text) ?? 3,
      },
      _ => {'descriptionContains': matchCtrl.text.trim()},
    };
    await notifier.createRule(
      name: nameCtrl.text.trim(),
      triggerType: triggerType,
      condition: condition,
      actionType: AutomationActionTypes.createNotification,
      action: {'title': titleCtrl.text.trim()},
      priority: int.tryParse(priorityCtrl.text) ?? 100,
    );
  }
}
