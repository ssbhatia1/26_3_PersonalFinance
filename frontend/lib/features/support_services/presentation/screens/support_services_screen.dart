import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/support_request.dart';
import '../../data/services/support_diagnostics_service.dart';
import 'helpdesk_portal_screen.dart';
import '../providers/support_provider.dart';

class SupportServicesScreen extends ConsumerWidget {
  const SupportServicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(supportProvider);
    final notifier = ref.read(supportProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Support & Diagnostics'),
        actions: [
          IconButton(
            tooltip: 'Open live helpdesk',
            icon: const Icon(Icons.support_agent_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const HelpdeskPortalScreen(),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Refresh Diagnostics',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: notifier.refresh,
          ),
          IconButton(
            tooltip: 'New Support Request',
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
                    Icon(Icons.privacy_tip_outlined),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        SupportDiagnosticsService.localHelpdeskNotice,
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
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
              'Local Data Integrity Diagnostics',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (state.diagnostics == null)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Sign in to generate local diagnostics.'),
                ),
              )
            else
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Schema Version: v${state.diagnostics!.schemaVersion}',
                      ),
                      Text(
                        'SQLite Integrity: ${state.diagnostics!.sqliteIntegrityResult}',
                      ),
                      Text(
                        'Foreign Key Violations: ${state.diagnostics!.foreignKeyViolationCount}',
                      ),
                      const Divider(),
                      Text(
                        'Active Accounts: ${state.diagnostics!.activeAccountCount}',
                      ),
                      Text(
                        'Active Transactions: ${state.diagnostics!.activeTransactionCount}',
                      ),
                      Text('Loans: ${state.diagnostics!.activeLoanCount}'),
                      Text(
                        'Sync Outbox Pending: ${state.diagnostics!.syncOutboxPendingCount}',
                      ),
                      Text(
                        'Sync Outbox Blocked: ${state.diagnostics!.syncOutboxBlockedCount}',
                      ),
                      Text(
                        'Open Sync Conflicts: ${state.diagnostics!.openConflictCount}',
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),
            const Text(
              'Local Support Requests',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (state.requests.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No support request drafts yet. Tap + to prepare one with sanitized diagnostics.',
                  ),
                ),
              )
            else
              for (final req in state.requests)
                Card(
                  child: ListTile(
                    title: Text(req.subject),
                    subtitle: Text(
                      '${SupportCategories.label(req.category)} • '
                      '${SupportStatuses.label(req.status)}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Copy export JSON',
                          icon: const Icon(Icons.copy_all_outlined),
                          onPressed: () async {
                            final json = await notifier.exportPackage(req.id);
                            if (json != null && context.mounted) {
                              await Clipboard.setData(
                                ClipboardData(text: json),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Sanitized support package copied to clipboard.',
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                        IconButton(
                          tooltip: 'Delete draft',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () => notifier.deleteRequest(req.id),
                        ),
                      ],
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
    SupportNotifier notifier,
  ) async {
    final subjectCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String category = SupportCategories.bugReport;
    bool includeDiagnostics = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('New Support Request Draft'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: subjectCtrl,
                  decoration: const InputDecoration(labelText: 'Subject'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: SupportCategories.all
                      .map(
                        (c) => DropdownMenuItem(
                          value: c,
                          child: Text(SupportCategories.label(c)),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => category = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: 'Description'),
                  maxLines: 3,
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: includeDiagnostics,
                  title: const Text('Attach sanitized diagnostics'),
                  subtitle: const Text('Excludes passwords, tokens & notes'),
                  onChanged: (v) =>
                      setLocal(() => includeDiagnostics = v ?? true),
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
              child: const Text('Save Draft'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true &&
        subjectCtrl.text.trim().isNotEmpty &&
        descCtrl.text.trim().isNotEmpty) {
      await notifier.createRequest(
        subject: subjectCtrl.text.trim(),
        category: category,
        description: descCtrl.text.trim(),
        includeSanitizedDiagnostics: includeDiagnostics,
      );
    }
  }
}
