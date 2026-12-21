import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/sync/sync_coordinator.dart';
import '../providers/sync_provider.dart';

class SyncStatusScreen extends ConsumerStatefulWidget {
  const SyncStatusScreen({super.key});

  @override
  ConsumerState<SyncStatusScreen> createState() => _SyncStatusScreenState();
}

class _SyncStatusScreenState extends ConsumerState<SyncStatusScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref.read(syncOverviewProvider.notifier).refreshStatus();
      }
    });
  }

  Future<void> _showLinkAccountDialog() async {
    final notifier = ref.read(syncOverviewProvider.notifier);
    final urlController = TextEditingController(
      text: ref.read(syncOverviewProvider).baseUrl ?? 'http://127.0.0.1:8080',
    );
    final emailController = TextEditingController();
    final passwordController = TextEditingController();
    final nameController = TextEditingController();
    final deviceNameController = TextEditingController(text: 'Primary Device');
    var registerMode = false;
    var submitting = false;
    String? dialogError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            registerMode ? 'Create Sync Account & Link' : 'Sign In & Link Device',
          ),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'SQLite stays your primary local ledger. Linking signs this device into your optional sync server.',
                    style: TextStyle(fontSize: 12.5, color: Colors.grey),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: urlController,
                    decoration: const InputDecoration(
                      labelText: 'Backend Server URL',
                      hintText: 'http://127.0.0.1:8080',
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (registerMode) ...[
                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(labelText: 'Full Name'),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: emailController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Backend Email'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passwordController,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Password'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: deviceNameController,
                    decoration: const InputDecoration(labelText: 'Device Label'),
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      dialogError!,
                      style: const TextStyle(color: AppColors.error, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: submitting
                        ? null
                        : () => setDialogState(() {
                              registerMode = !registerMode;
                              dialogError = null;
                            }),
                    child: Text(
                      registerMode
                          ? 'Already have a backend account? Sign in'
                          : 'Need a new backend account? Register',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: submitting
                  ? null
                  : () async {
                      setDialogState(() {
                        submitting = true;
                        dialogError = null;
                      });
                      final ok = await notifier.linkBackendAccount(
                        baseUrl: urlController.text,
                        email: emailController.text,
                        password: passwordController.text,
                        fullName: nameController.text,
                        displayName: deviceNameController.text,
                        registerMode: registerMode,
                      );
                      if (!ctx.mounted) return;
                      if (ok) {
                        Navigator.pop(ctx);
                        await notifier.synchronizeNow();
                      } else {
                        setDialogState(() {
                          submitting = false;
                          dialogError = ref.read(syncOverviewProvider).lastError ??
                              'Could not authenticate.';
                        });
                      }
                    },
              child: Text(
                submitting
                    ? 'Connecting...'
                    : (registerMode ? 'Register & Link' : 'Sign In & Link'),
              ),
            ),
          ],
        ),
      ),
    );

    urlController.dispose();
    emailController.dispose();
    passwordController.dispose();
    nameController.dispose();
    deviceNameController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(syncOverviewProvider);
    final notifier = ref.read(syncOverviewProvider.notifier);
    final lastSyncedLabel = state.lastSyncedAt == null
        ? 'Never'
        : DateFormat('yyyy-MM-dd HH:mm:ss').format(state.lastSyncedAt!);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Synchronization'),
        actions: [
          if (state.isLinked)
            IconButton(
              tooltip: 'Synchronize now',
              icon: state.isSyncing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_rounded),
              onPressed: state.isSyncing ? null : () => notifier.synchronizeNow(),
            ),
        ],
      ),
      body: state.isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () => notifier.refreshStatus(),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.offline_bolt_outlined),
                      title: Text('Local-first mode'),
                      subtitle: Text(
                        'Financial records continue working in SQLite without a server connection.',
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading: Icon(
                            state.isSyncing
                                ? Icons.sync
                                : state.phase == SyncUiPhase.authExpired ||
                                        state.phase == SyncUiPhase.needsAttention
                                    ? Icons.warning_amber_rounded
                                    : Icons.cloud_done_outlined,
                          ),
                          title: const Text('Sync state'),
                          subtitle: Text('Last successful sync: $lastSyncedLabel'),
                          trailing: Text(
                            state.phaseLabel,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (state.lastError != null && state.lastError!.isNotEmpty) ...[
                          const Divider(height: 1),
                          ListTile(
                            leading: const Icon(
                              Icons.error_outline,
                              color: AppColors.error,
                            ),
                            title: const Text('Latest status notice'),
                            subtitle: Text(state.lastError!),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.pending_actions_outlined),
                          title: const Text('Pending changes'),
                          trailing: Text('${state.pendingCount}'),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.replay_outlined),
                          title: const Text('Retry / failed queue'),
                          subtitle: Text(
                            'Failed: ${state.blockedFailedCount}, awaiting backoff retry: ${state.retryCount}',
                          ),
                          trailing: Text(
                            '${state.blockedFailedCount + state.retryCount}',
                          ),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.sync_problem_outlined),
                          title: const Text('Blocked unsupported records'),
                          subtitle: const Text(
                            'Preserved locally; server sync API currently covers categories, accounts, and transactions.',
                          ),
                          trailing: Text('${state.blockedUnsupportedCount}'),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.merge_type_outlined),
                          title: const Text('Conflicts requiring attention'),
                          trailing: Text('${state.conflictCount}'),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.cloud_done_outlined),
                          title: const Text('Acknowledged changes'),
                          trailing: Text('${state.acknowledgedCount}'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      if (!state.isLinked)
                        ElevatedButton.icon(
                          onPressed: _showLinkAccountDialog,
                          icon: const Icon(Icons.link_rounded),
                          label: const Text('Link Backend Account'),
                        )
                      else ...[
                        ElevatedButton.icon(
                          onPressed:
                              state.isSyncing ? null : () => notifier.synchronizeNow(),
                          icon: const Icon(Icons.sync_rounded),
                          label: const Text('Sync Now'),
                        ),
                        OutlinedButton.icon(
                          onPressed: state.isSyncing ||
                                  (state.blockedFailedCount == 0 && state.retryCount == 0)
                              ? null
                              : () => notifier.retryBlockedAndFailed(),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Retry Failed'),
                        ),
                        if (state.blockedUnsupportedCount > 0)
                          OutlinedButton.icon(
                            onPressed: state.isSyncing
                                ? null
                                : () => notifier.retryBlockedAndFailed(
                                      includeUnsupported: true,
                                    ),
                            icon: const Icon(Icons.replay_circle_filled_outlined),
                            label: const Text('Retry Unsupported'),
                          ),
                        TextButton.icon(
                          onPressed: _showLinkAccountDialog,
                          icon: const Icon(Icons.manage_accounts_outlined),
                          label: const Text('Re-authenticate / Link'),
                        ),
                        TextButton.icon(
                          onPressed: state.isSyncing
                              ? null
                              : () => notifier.unlinkBackendAccount(),
                          icon: const Icon(Icons.link_off_rounded, color: AppColors.error),
                          label: const Text(
                            'Unlink Sync',
                            style: TextStyle(color: AppColors.error),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (state.isLinked) ...[
                    const SizedBox(height: 12),
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.devices_outlined),
                        title: Text(
                          state.remoteEmail?.isNotEmpty == true
                              ? 'Linked: ${state.remoteEmail}'
                              : 'Linked Remote Owner: ${state.remoteOwnerId ?? ""}',
                        ),
                        subtitle: Text(
                          'Device: ${state.deviceId ?? "-"}\nServer: ${state.baseUrl ?? "Configured externally"}',
                        ),
                        trailing: TextButton(
                          onPressed: () => notifier.loadDevices(),
                          child: const Text('Devices'),
                        ),
                      ),
                    ),
                    if (state.registeredDevices.isNotEmpty)
                      Card(
                        child: Column(
                          children: state.registeredDevices
                              .map(
                                (dev) => ListTile(
                                  dense: true,
                                  title: Text(
                                    '${dev['displayName'] ?? dev['id']} (${dev['platform']})',
                                  ),
                                  subtitle: Text(
                                    dev['revokedAt'] != null
                                        ? 'Revoked'
                                        : 'Active • last revision: ${dev['lastPulledRevision'] ?? 0}',
                                  ),
                                  trailing: dev['revokedAt'] == null &&
                                          dev['id'] != state.deviceId
                                      ? TextButton(
                                          onPressed: () => notifier.revokeRemoteDevice(
                                            dev['id'] as String,
                                          ),
                                          child: const Text('Revoke'),
                                        )
                                      : null,
                                ),
                              )
                              .toList(),
                        ),
                      ),
                  ],
                  if (state.openConflicts.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Unresolved Conflicts (${state.openConflicts.length})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    for (final conflict in state.openConflicts)
                      Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${conflict.entityType.toUpperCase()} • ${conflict.entityId}',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Policy: ${conflict.conflictType} (local: ${conflict.localOperation}, remote: ${conflict.remoteOperation}, server rev ${conflict.serverRevision})',
                                style: const TextStyle(fontSize: 12, color: Colors.grey),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Local snapshot: ${conflict.localPayloadJson}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12),
                              ),
                              if (conflict.remotePayloadJson != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Server snapshot: ${conflict.remotePayloadJson}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  OutlinedButton(
                                    onPressed: state.isSyncing
                                        ? null
                                        : () => notifier.resolveConflict(
                                              conflictId: conflict.id,
                                              choice:
                                                  ConflictResolutionChoice.keepRemote,
                                            ),
                                    child: const Text('Keep Server'),
                                  ),
                                  const SizedBox(width: 8),
                                  ElevatedButton(
                                    onPressed: state.isSyncing
                                        ? null
                                        : () => notifier.resolveConflict(
                                              conflictId: conflict.id,
                                              choice: ConflictResolutionChoice.keepLocal,
                                            ),
                                    child: const Text('Keep Local'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                  if (state.blockedItems.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Blocked Queue Details (${state.blockedItems.length})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    for (final item in state.blockedItems)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: const Icon(Icons.block_outlined, color: AppColors.error),
                          title: Text('${item.entityType} (${item.operation}) • ${item.entityId}'),
                          subtitle: Text(item.explanation),
                          trailing: Text(item.errorCode),
                        ),
                      ),
                  ],
                  const SizedBox(height: 12),
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.cloud_outlined),
                      title: Text('Optional backend synchronization'),
                      subtitle: Text(
                        'SQLite remains the local source of truth. When an authenticated backend session is configured, queued changes push idempotently and server changes pull safely.',
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
