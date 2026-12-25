import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/currency_metrics.dart';
import '../../../../core/widgets/app_logo.dart';
import '../../../investments/presentation/providers/investment_provider.dart';
import '../../../investments/presentation/screens/investments_screen.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../../transactions/presentation/screens/transaction_form_screen.dart';
import '../../data/models/account.dart';
import '../../data/models/account_validation.dart';
import '../providers/account_provider.dart';
import '../widgets/account_adjustment_dialog.dart';
import '../widgets/account_form_dialog.dart';
import '../widgets/delete_account_dialog.dart';
import 'account_detail_screen.dart';

class AccountsScreen extends ConsumerStatefulWidget {
  const AccountsScreen({super.key});

  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  String _statusFilter = 'all'; // 'all', 'active', 'frozen', 'closed'

  void _openTransfer(BuildContext context, {String? sourceAccountId}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => TransactionFormScreen(
        preselectedAccountId: sourceAccountId,
        initialTabIndex: 2, // Transfer tab
      ),
    );
  }

  Future<void> _openAddAccount(BuildContext context) async {
    final added = await showDialog<bool>(
      context: context,
      builder: (ctx) => const AccountFormDialog(),
    );
    if (added == true && context.mounted) {
      await ref.read(accountProvider.notifier).loadAccounts();
    }
  }

  Future<void> _openEditAccount(BuildContext context, Account acc) async {
    final updated = await showDialog<bool>(
      context: context,
      builder: (ctx) => AccountFormDialog(accountToEdit: acc),
    );
    if (updated == true && context.mounted) {
      await ref.read(accountProvider.notifier).loadAccounts();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Account details for ${acc.name} updated successfully'),
        ),
      );
    }
  }

  Future<void> _openAccountAdjustment(BuildContext context, Account acc) async {
    if (AccountValidation.normalizeStatus(acc.status) != 'active') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Reactivate this account before adjusting its balance.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }
    final adjusted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AccountAdjustmentDialog(account: acc),
    );
    if (adjusted == true && context.mounted) {
      await ref.read(accountProvider.notifier).loadAccounts();
    }
  }

  Future<void> _toggleArchiveAccount(BuildContext context, Account acc) async {
    final currentStatus = AccountValidation.normalizeStatus(acc.status);
    final nextStatus = currentStatus == 'closed' ? 'active' : 'closed';
    try {
      await ref
          .read(accountProvider.notifier)
          .updateAccountStatus(acc.id, nextStatus);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextStatus == 'closed'
                ? 'Account "${acc.name}" archived (closed).'
                : 'Account "${acc.name}" reactivated.',
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update status: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  void _openAccountDetail(
    BuildContext context,
    String accountId, {
    int initialTab = 0,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AccountDetailScreen(
          accountId: accountId,
          initialTabIndex: initialTab,
        ),
      ),
    );
  }

  void _openDeleteAccount(BuildContext context, Account acc) {
    showDialog(
      context: context,
      builder: (ctx) => DeleteAccountDialog(account: acc),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accountState = ref.watch(accountProvider);
    final settings = ref.watch(settingsProvider);
    final curr = settings.currency;
    final allAccounts = accountState.accounts;
    final filteredAccounts = _statusFilter == 'all'
        ? allAccounts
        : allAccounts
            .where(
              (a) =>
                  AccountValidation.normalizeStatus(a.status) == _statusFilter,
            )
            .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Accounts & Portfolios'),
        actions: [
          IconButton(
            icon: const Icon(Icons.swap_horiz_rounded),
            tooltip: 'Transfer Funds Between Accounts',
            onPressed: () => _openTransfer(context),
          ),
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: 'Add Account',
            onPressed: () => _openAddAccount(context),
          ),
        ],
      ),
      body: _buildBody(
        context,
        accountState: accountState,
        allAccounts: allAccounts,
        filteredAccounts: filteredAccounts,
        defaultCurrencySymbol: curr,
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required AccountState accountState,
    required List<Account> allAccounts,
    required List<Account> filteredAccounts,
    required String defaultCurrencySymbol,
  }) {
    if (accountState.isLoading && allAccounts.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (accountState.error != null && allAccounts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 48,
                color: AppColors.error,
              ),
              const SizedBox(height: 12),
              const Text(
                'Unable to load accounts',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                accountState.error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () =>
                    ref.read(accountProvider.notifier).loadAccounts(),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (allAccounts.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppLogo(size: 64, borderRadius: 16, showShadow: true),
            const SizedBox(height: 16),
            const Text(
              'No accounts configured yet',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: () => _openAddAccount(context),
              icon: const Icon(Icons.add),
              label: const Text('Add Your First Account'),
            ),
          ],
        ),
      );
    }

    bool isBankOrSalary(Account a) {
      final spec = AccountValidation.findTypeSpec(a.type);
      if (spec != null) {
        return spec.category == 'bank' && spec.code != 'debit_card';
      }
      final t = a.type.toLowerCase();
      return !a.isCreditCard &&
          !a.isLoan &&
          (t.contains('bank') ||
              t.contains('salary') ||
              t.contains('savings') ||
              t.contains('current'));
    }

    bool isCashOrWallet(Account a) {
      final spec = AccountValidation.findTypeSpec(a.type);
      if (spec != null) {
        return spec.category == 'cash' || spec.category == 'wallet';
      }
      final t = a.type.toLowerCase();
      return t.contains('cash') || t.contains('wallet') || t.contains('upi');
    }

    bool isDepositOrInvestment(Account a) {
      final spec = AccountValidation.findTypeSpec(a.type);
      if (spec != null) {
        return spec.category == 'investment';
      }
      final t = a.type.toLowerCase();
      return t.contains('deposit') || t.contains('investment');
    }

    final bankAccounts = filteredAccounts.where(isBankOrSalary).toList();
    final cashAccounts = filteredAccounts.where(isCashOrWallet).toList();
    final creditCards = filteredAccounts.where((a) => a.isCreditCard).toList();
    final investmentAccounts =
        filteredAccounts.where(isDepositOrInvestment).toList();
    final loanAccounts = filteredAccounts.where((a) => a.isLoan).toList();
    final shownIds = {
      ...bankAccounts.map((a) => a.id),
      ...cashAccounts.map((a) => a.id),
      ...creditCards.map((a) => a.id),
      ...investmentAccounts.map((a) => a.id),
      ...loanAccounts.map((a) => a.id),
    };
    final otherAccounts =
        filteredAccounts.where((a) => !shownIds.contains(a.id)).toList();

    return ListView(
      padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 80),
      children: [
        if (accountState.error != null) ...[
          Card(
            color: AppColors.error.withAlpha(20),
            child: ListTile(
              leading: const Icon(
                Icons.warning_amber_rounded,
                color: AppColors.error,
              ),
              title: Text(accountState.error!),
              trailing: TextButton(
                onPressed: () =>
                    ref.read(accountProvider.notifier).loadAccounts(),
                child: const Text('Retry'),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Status filter chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _statusFilterChip('all', 'All (${allAccounts.length})'),
              const SizedBox(width: 8),
              _statusFilterChip(
                'active',
                'Active (${allAccounts.where((a) => AccountValidation.normalizeStatus(a.status) == 'active').length})',
              ),
              const SizedBox(width: 8),
              _statusFilterChip(
                'frozen',
                'Frozen (${allAccounts.where((a) => AccountValidation.normalizeStatus(a.status) == 'frozen').length})',
              ),
              const SizedBox(width: 8),
              _statusFilterChip(
                'closed',
                'Archived (${allAccounts.where((a) => AccountValidation.normalizeStatus(a.status) == 'closed').length})',
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Investments Portfolio Banner
        Consumer(
          builder: (context, ref, _) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final invSummary = ref.watch(investmentSummaryProvider);
            final totalCurrent =
                invSummary['totalCurrentValue'] as double? ?? 0.0;
            final activeCount = invSummary['activeCount'] as int? ?? 0;
            return InkWell(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const InvestmentsScreen()),
                );
              },
              borderRadius: BorderRadius.circular(16),
              child: Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.investment.withAlpha(isDark ? 50 : 25),
                      AppColors.primary.withAlpha(isDark ? 30 : 15),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.investment.withAlpha(60),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.investment.withAlpha(30),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.trending_up_rounded,
                        color: AppColors.investment,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Investments Portfolio',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$activeCount Active Assets (FD, RD, Mutual Funds, Stocks, Bonds)',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? Colors.grey[400]
                                  : Colors.grey[600],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          CurrencyFormatter.format(
                            totalCurrent,
                            symbol: defaultCurrencySymbol,
                          ),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: AppColors.investment,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Manage',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.investment,
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: AppColors.investment,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),

        if (filteredAccounts.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Text(
                    'No accounts match the selected filter.',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => setState(() => _statusFilter = 'all'),
                    child: const Text('Show All Accounts'),
                  ),
                ],
              ),
            ),
          ),

        _buildAccountSection(
          context,
          title: 'Bank & Salary Accounts',
          icon: Icons.account_balance_rounded,
          color: AppColors.primary,
          accounts: bankAccounts,
          syncStatuses: accountState.syncStatuses,
          defaultCurrencySymbol: defaultCurrencySymbol,
        ),
        _buildAccountSection(
          context,
          title: 'Cash & Digital Wallets',
          icon: Icons.payments_rounded,
          color: AppColors.asset,
          accounts: cashAccounts,
          syncStatuses: accountState.syncStatuses,
          defaultCurrencySymbol: defaultCurrencySymbol,
        ),
        _buildAccountSection(
          context,
          title: 'Credit Cards',
          icon: Icons.credit_card_rounded,
          color: AppColors.liability,
          accounts: creditCards,
          syncStatuses: accountState.syncStatuses,
          defaultCurrencySymbol: defaultCurrencySymbol,
        ),
        _buildAccountSection(
          context,
          title: 'Fixed Deposits & Investments',
          icon: Icons.trending_up_rounded,
          color: AppColors.investment,
          accounts: investmentAccounts,
          syncStatuses: accountState.syncStatuses,
          defaultCurrencySymbol: defaultCurrencySymbol,
        ),
        _buildAccountSection(
          context,
          title: 'Loans & Receivables',
          icon: Icons.handshake_rounded,
          color: AppColors.warning,
          accounts: loanAccounts,
          syncStatuses: accountState.syncStatuses,
          defaultCurrencySymbol: defaultCurrencySymbol,
        ),
        _buildAccountSection(
          context,
          title: 'Debit Cards & Other Accounts',
          icon: Icons.credit_card_outlined,
          color: Colors.teal,
          accounts: otherAccounts,
          syncStatuses: accountState.syncStatuses,
          defaultCurrencySymbol: defaultCurrencySymbol,
        ),
        const SizedBox(height: 80),
      ],
    );
  }

  Widget _statusFilterChip(String value, String label) {
    final selected = _statusFilter == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _statusFilter = value),
    );
  }

  String _formatSectionTotal(List<Account> accounts, String fallbackSymbol) {
    final totalsByCurrency = <String, double>{};
    for (final a in accounts) {
      totalsByCurrency.update(
        a.currency.toUpperCase(),
        (prev) => prev + a.currentBalance,
        ifAbsent: () => a.currentBalance,
      );
    }
    return totalsByCurrency.entries
        .map((entry) {
          final sym = CurrencyMetricsCalculator.symbolForCode(
            entry.key,
            fallbackSymbol,
          );
          final digits = AccountValidation.decimalDigitsForCurrency(entry.key);
          return CurrencyFormatter.format(
            entry.value,
            symbol: sym,
            decimalDigits: digits,
          );
        })
        .join('  •  ');
  }

  Widget _buildAccountSection(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Color color,
    required List<Account> accounts,
    required Map<String, String> syncStatuses,
    required String defaultCurrencySymbol,
  }) {
    if (accounts.isEmpty) return const SizedBox.shrink();

    final sectionSummary = _formatSectionTotal(accounts, defaultCurrencySymbol);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: color, size: 20),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  sectionSummary,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: color,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        Card(
          child: ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: accounts.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (ctx, idx) {
              final acc = accounts[idx];
              final isNegative = acc.currentBalance < 0;
              final accCurrency = acc.currency.toUpperCase();
              final sym = CurrencyMetricsCalculator.symbolForCode(
                accCurrency,
                defaultCurrencySymbol,
              );
              final digits =
                  AccountValidation.decimalDigitsForCurrency(accCurrency);
              final normalizedStatus =
                  AccountValidation.normalizeStatus(acc.status);
              final syncBadge = syncStatuses[acc.id];

              return ListTile(
                onTap: () => _openAccountDetail(context, acc.id),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        acc.name,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _statusBadge(normalizedStatus),
                    if (syncBadge != null) ...[
                      const SizedBox(width: 6),
                      _syncStatusChip(syncBadge),
                    ],
                  ],
                ),
                subtitle: Text(
                  acc.institution != null
                      ? '${acc.institution} • ${acc.type} • $accCurrency'
                      : '${acc.type} • $accCurrency',
                  style: const TextStyle(fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          CurrencyFormatter.format(
                            acc.currentBalance,
                            symbol: sym,
                            decimalDigits: digits,
                          ),
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                            color: isNegative
                                ? AppColors.expense
                                : AppColors.income,
                          ),
                        ),
                        if (acc.isCreditCard)
                          Text(
                            'Available: ${CurrencyFormatter.formatCompact(acc.availableCredit, symbol: sym)}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.grey,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert_rounded, size: 20),
                      tooltip: 'Account Options',
                      onSelected: (action) {
                        if (action == 'edit') {
                          _openEditAccount(context, acc);
                        } else if (action == 'adjust') {
                          _openAccountAdjustment(context, acc);
                        } else if (action == 'transfer') {
                          _openTransfer(context, sourceAccountId: acc.id);
                        } else if (action == 'archive') {
                          _toggleArchiveAccount(context, acc);
                        } else if (action == 'details') {
                          _openAccountDetail(context, acc.id, initialTab: 3);
                        } else if (action == 'transactions') {
                          _openAccountDetail(context, acc.id, initialTab: 0);
                        } else if (action == 'spending') {
                          _openAccountDetail(context, acc.id, initialTab: 1);
                        } else if (action == 'adjustments') {
                          _openAccountDetail(context, acc.id, initialTab: 2);
                        } else if (action == 'delete') {
                          _openDeleteAccount(context, acc);
                        }
                      },
                      itemBuilder: (ctx) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Row(
                            children: [
                              Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: AppColors.primary,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Edit Account Data',
                                style: TextStyle(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'adjust',
                          child: Row(
                            children: [
                              Icon(
                                Icons.tune_rounded,
                                size: 18,
                                color: AppColors.income,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Adjust / Change Balance',
                                style: TextStyle(
                                  color: AppColors.income,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (normalizedStatus == 'active')
                          const PopupMenuItem(
                            value: 'transfer',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.swap_horiz_rounded,
                                  size: 18,
                                  color: AppColors.transfer,
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Transfer Funds',
                                  style: TextStyle(
                                    color: AppColors.transfer,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const PopupMenuDivider(),
                        const PopupMenuItem(
                          value: 'transactions',
                          child: Row(
                            children: [
                              Icon(Icons.receipt_long_rounded, size: 18),
                              SizedBox(width: 8),
                              Text('View Transactions'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'spending',
                          child: Row(
                            children: [
                              Icon(Icons.pie_chart_rounded, size: 18),
                              SizedBox(width: 8),
                              Text('Account Spending'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'adjustments',
                          child: Row(
                            children: [
                              Icon(Icons.history_rounded, size: 18),
                              SizedBox(width: 8),
                              Text('Adjustments History'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'details',
                          child: Row(
                            children: [
                              Icon(Icons.info_outline_rounded, size: 18),
                              SizedBox(width: 8),
                              Text('Account Configuration'),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'archive',
                          child: Row(
                            children: [
                              Icon(
                                normalizedStatus == 'closed'
                                    ? Icons.unarchive_outlined
                                    : Icons.archive_outlined,
                                size: 18,
                                color: AppColors.warning,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                normalizedStatus == 'closed'
                                    ? 'Reactivate Account'
                                    : 'Archive Account',
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(
                                Icons.delete_outline_rounded,
                                color: AppColors.error,
                                size: 18,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Delete Account',
                                style: TextStyle(color: AppColors.error),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _statusBadge(String normalizedStatus) {
    final Color color;
    final String label;
    switch (normalizedStatus) {
      case 'closed':
        color = Colors.grey;
        label = 'ARCHIVED';
        break;
      case 'frozen':
        color = AppColors.warning;
        label = 'FROZEN';
        break;
      default:
        color = AppColors.income;
        label = 'ACTIVE';
        break;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _syncStatusChip(String status) {
    final Color color;
    final String label;
    switch (status) {
      case 'synced':
        color = AppColors.income;
        label = 'SYNCED';
        break;
      case 'conflict':
      case 'blocked':
        color = AppColors.error;
        label = status.toUpperCase();
        break;
      default:
        color = AppColors.primary;
        label = status.toUpperCase();
        break;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: color.withAlpha(20),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
