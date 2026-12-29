import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/currency_formatter.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../data/models/household_models.dart';
import '../../data/repositories/household_repository.dart';
import '../providers/household_provider.dart';

class HouseholdScreen extends ConsumerWidget {
  const HouseholdScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(householdProvider);
    final notifier = ref.read(householdProvider.notifier);
    final currentUserId = ref.watch(authProvider.select((s) => s.user?.id));
    final myAccounts = ref.watch(accountProvider).accounts;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Household Finance'),
        actions: [
          IconButton(
            tooltip: 'Create Household',
            icon: const Icon(Icons.group_add_rounded),
            onPressed: () => _showCreateDialog(context, notifier),
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: notifier.refresh,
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
                        HouseholdRepository.localSyncNotice,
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
            const SizedBox(height: 12),
            if (state.isLoading && state.households.isEmpty)
              const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
            else if (state.households.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      const Icon(Icons.home_outlined, size: 48),
                      const SizedBox(height: 8),
                      const Text(
                        'No households yet',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Create a household to explicitly share selected accounts with verified local member profiles.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Create Household'),
                        onPressed: () => _showCreateDialog(context, notifier),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              DropdownButtonFormField<String>(
                value: state.selectedHouseholdId,
                decoration: const InputDecoration(
                  labelText: 'Active Household',
                  border: OutlineInputBorder(),
                ),
                items: state.households
                    .map(
                      (h) => DropdownMenuItem(
                        value: h.id,
                        child: Text(
                          '${h.name} (${HouseholdRoles.label(h.myRole)})',
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (id) {
                  if (id != null) notifier.selectHousehold(id);
                },
              ),
              if (state.selectedDetail != null) ...[
                const SizedBox(height: 16),
                _buildSummaryCard(state.selectedDetail!),
                const SizedBox(height: 16),
                _buildMembersCard(context, state.selectedDetail!, notifier),
                const SizedBox(height: 16),
                _buildSharedAccountsCard(
                  context,
                  state.selectedDetail!,
                  currentUserId,
                  myAccounts
                      .map((a) => (id: a.id, name: a.name, currency: a.currency))
                      .toList(),
                  notifier,
                ),
                const SizedBox(height: 16),
                _buildTransactionsCard(state.sharedTransactions),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(HouseholdDetail detail) {
    final h = detail.household;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              h.name,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'Role: ${HouseholdRoles.label(h.myRole)} • '
              '${h.activeMemberCount} active member(s) • '
              '${h.sharedAccountCount} shared account(s)',
            ),
            if (h.totalsByCurrency.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: h.totalsByCurrency.entries
                    .map(
                      (e) => Chip(
                        label: Text(
                          '${e.key}: ${CurrencyFormatter.format(e.value, symbol: '${e.key} ')}',
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMembersCard(
    BuildContext context,
    HouseholdDetail detail,
    HouseholdNotifier notifier,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Members',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                if (detail.household.canManageMembers)
                  TextButton.icon(
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('Add'),
                    onPressed: () => _showAddMemberDialog(context, notifier),
                  ),
              ],
            ),
            for (final m in detail.members)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_outline_rounded),
                title: Text(m.displayName ?? m.invitedEmail ?? m.userId),
                subtitle: Text(
                  '${HouseholdRoles.label(m.role)} • ${m.status}',
                ),
                trailing: detail.household.canManageMembers &&
                        m.role != HouseholdRoles.owner &&
                        m.isActive
                    ? IconButton(
                        tooltip: 'Revoke member',
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () => notifier.revokeMember(m.id),
                      )
                    : null,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSharedAccountsCard(
    BuildContext context,
    HouseholdDetail detail,
    String? currentUserId,
    List<({String id, String name, String currency})> myAccounts,
    HouseholdNotifier notifier,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Shared Accounts',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                if (myAccounts.isNotEmpty)
                  TextButton.icon(
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('Share'),
                    onPressed: () =>
                        _showShareAccountDialog(context, myAccounts, notifier),
                  ),
              ],
            ),
            if (detail.sharedAccounts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No accounts shared yet. Personal accounts remain private.'),
              )
            else
              for (final a in detail.sharedAccounts)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.account_balance_wallet_outlined),
                  title: Text(a.accountName),
                  subtitle: Text(
                    '${a.currencyCode} • ${HouseholdSharePermissions.label(a.permission)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        a.formattedBalance,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (a.ownerUserId == currentUserId ||
                          detail.household.myRole == HouseholdRoles.owner)
                        IconButton(
                          tooltip: 'Revoke share',
                          icon: const Icon(Icons.link_off_rounded),
                          onPressed: () => notifier.revokeShare(a.shareId),
                        ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildTransactionsCard(List<HouseholdTransactionItem> items) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Recent Shared Account Transactions',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (items.isEmpty)
              const Text('No transactions recorded on shared accounts yet.')
            else
              for (final tx in items.take(20))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    tx.description.isEmpty ? tx.type : tx.description,
                  ),
                  subtitle: Text(
                    '${tx.accountName} • ${tx.date.toIso8601String().substring(0, 10)}',
                  ),
                  trailing: Text(
                    CurrencyFormatter.format(tx.amount, symbol: '${tx.currencyCode} '),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreateDialog(
    BuildContext context,
    HouseholdNotifier notifier,
  ) async {
    final controller = TextEditingController();
    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create Household'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Household name'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (created != null && created.isNotEmpty) {
      await notifier.createHousehold(created);
    }
  }

  Future<void> _showAddMemberDialog(
    BuildContext context,
    HouseholdNotifier notifier,
  ) async {
    final emailCtrl = TextEditingController();
    String selectedRole = HouseholdRoles.viewer;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Add Household Member'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: emailCtrl,
                decoration: const InputDecoration(labelText: 'Member email'),
                keyboardType: TextInputType.emailAddress,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: selectedRole,
                decoration: const InputDecoration(labelText: 'Role'),
                items: HouseholdRoles.assignable
                    .map(
                      (r) => DropdownMenuItem(
                        value: r,
                        child: Text(HouseholdRoles.label(r)),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setLocal(() => selectedRole = v);
                },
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
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && emailCtrl.text.trim().isNotEmpty) {
      await notifier.addMember(emailCtrl.text.trim(), selectedRole);
    }
  }

  Future<void> _showShareAccountDialog(
    BuildContext context,
    List<({String id, String name, String currency})> accounts,
    HouseholdNotifier notifier,
  ) async {
    String selectedAccountId = accounts.first.id;
    String selectedPermission = HouseholdSharePermissions.view;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Share Personal Account'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: selectedAccountId,
                decoration: const InputDecoration(labelText: 'Account'),
                items: accounts
                    .map(
                      (a) => DropdownMenuItem(
                        value: a.id,
                        child: Text('${a.name} (${a.currency})'),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setLocal(() => selectedAccountId = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: selectedPermission,
                decoration: const InputDecoration(labelText: 'Permission'),
                items: HouseholdSharePermissions.all
                    .map(
                      (p) => DropdownMenuItem(
                        value: p,
                        child: Text(HouseholdSharePermissions.label(p)),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setLocal(() => selectedPermission = v);
                },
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
              child: const Text('Share'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await notifier.shareAccount(selectedAccountId, selectedPermission);
    }
  }
}
