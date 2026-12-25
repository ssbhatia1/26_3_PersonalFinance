import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../core/widgets/app_logo.dart';
import '../../../reports/data/models/report.dart';
import '../../../accounts/presentation/screens/accounts_screen.dart';
import '../../../accounts/data/models/account.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../../../budgets/presentation/providers/budget_provider.dart';
import '../../../financial_goals/presentation/providers/goal_provider.dart';
import '../../../investments/presentation/providers/investment_provider.dart';
import '../../../investments/data/models/investment.dart';
import '../../../loans/presentation/providers/loan_provider.dart';
import '../../../loans/data/models/loan.dart';
import '../../../recurring_transactions/presentation/providers/recurring_provider.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';
import '../../../reports/presentation/screens/reports_screen.dart';
import '../../data/dashboard_remote_provider.dart';
import '../widgets/budget_progress_card.dart';
import '../widgets/financial_runway_card.dart';
import '../widgets/income_vs_expense_donut_card.dart';
import '../widgets/investment_portfolio_card.dart';
import '../widgets/kpi_summary_metric_card.dart';
import '../widgets/net_worth_growth_card.dart';
import '../widgets/savings_goal_card.dart';
import '../widgets/dashboard_remote_snapshot_card.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  String _selectedPeriod = 'Last 6 Months';
  final List<String> _periodOptions = [
    'Last 6 Months',
    'This Month',
    'Last 30 Days',
    'This Year',
  ];

  @override
  void initState() {
    super.initState();
    Future.microtask(_processDueRecurringTransactions);
  }

  Future<void> _processDueRecurringTransactions() async {
    if (!mounted) return;
    try {
      await ref.read(recurringProvider.notifier).processDue();
    } catch (_) {
      // Recurring processing is best-effort during dashboard startup. The
      // recurring screen exposes failures without blocking dashboard loading.
    }
  }

  (DateTime, DateTime) _resolveDateRange(String period) {
    final now = DateTime.now();
    switch (period) {
      case 'This Month':
        return (
          DateTime(now.year, now.month, 1),
          DateTime(now.year, now.month + 1, 0, 23, 59, 59),
        );
      case 'Last 30 Days':
        return (now.subtract(const Duration(days: 30)), now);
      case 'This Year':
        return (
          DateTime(now.year, 1, 1),
          DateTime(now.year, 12, 31, 23, 59, 59),
        );
      case 'Last 6 Months':
      default:
        return (
          DateTime(now.year, now.month - 5, 1),
          DateTime(now.year, now.month + 1, 0, 23, 59, 59),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final accountState = ref.watch(accountProvider);
    final txState = ref.watch(transactionProvider);
    final settings = ref.watch(settingsProvider);
    final budgetState = ref.watch(budgetProvider);
    final investmentState = ref.watch(investmentProvider);
    final loanState = ref.watch(loanProvider);
    final goalsAsync = ref.watch(goalProvider);
    final allTxsAsync = ref.watch(allTransactionsProvider);

    final isLoading =
        accountState.isLoading ||
        txState.isLoading ||
        budgetState.isLoading ||
        investmentState.isLoading ||
        loanState.isLoading ||
        goalsAsync.isLoading ||
        allTxsAsync.isLoading;
    final loadError =
        accountState.error ??
        txState.error ??
        budgetState.error ??
        investmentState.error ??
        loanState.error ??
        (goalsAsync.hasError ? goalsAsync.error.toString() : null) ??
        (allTxsAsync.hasError ? allTxsAsync.error.toString() : null);
    if (isLoading) {
      return _buildDataStatus(
        title: 'Loading your financial data',
        message:
            'Your dashboard will appear when local records finish loading.',
        child: const CircularProgressIndicator(),
      );
    }
    if (loadError != null) {
      return _buildDataStatus(
        title: 'Unable to load your financial data',
        message: loadError,
        child: FilledButton.icon(
          onPressed: _reloadDashboardData,
          icon: const Icon(Icons.refresh),
          label: const Text('Try again'),
        ),
      );
    }

    final goals = goalsAsync.value!;
    final allTransactions = allTxsAsync.value!;
    final curr = settings.currency;
    final currencyCode = _currencyCodeForSymbol(curr);
    final (start, end) = _resolveDateRange(_selectedPeriod);
    if (accountState.accounts.isEmpty &&
        allTransactions.isEmpty &&
        goals.isEmpty &&
        investmentState.investments.isEmpty &&
        budgetState.budgets.isEmpty) {
      return _buildDataStatus(
        title: 'Your finances start here',
        message:
            'Add an account to see balances, cash flow, and financial insights.',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilledButton.icon(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AccountsScreen()),
                );
              },
              icon: const Icon(Icons.add),
              label: const Text('Add account'),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: DashboardRemoteSnapshotCard(
                dateRange: DashboardDateRange(start, end),
              ),
            ),
          ],
        ),
      );
    }

    // Keep local totals within the selected currency; no exchange-rate source exists.
    final metrics = _localCurrencyMetrics(
      currencyCode: currencyCode,
      accounts: accountState.accounts,
      investments: investmentState.investments,
      loans: loanState.loans,
    );
    final netWorth = metrics['netWorth']!;
    final totalAssets = metrics['totalAssets']!;
    final totalLiabilities = metrics['totalLiabilities']!;
    final totalInvestments = metrics['totalInvestments']!;
    final totalBank = metrics['totalBank']!;
    final totalCash = metrics['totalCash']!;
    final liquidAssets = totalBank + totalCash;

    // Period Cash Flow
    final matchingCurrencyAccountIds = accountState.accounts
        .where((account) => account.currency.toUpperCase() == currencyCode)
        .map((account) => account.id)
        .toSet();
    final currencyTransactions = allTransactions
        .where((transaction) =>
            matchingCurrencyAccountIds.contains(transaction.sourceAccountId) &&
            transaction.status == 'completed')
        .toList();
    final currencyInvestments = investmentState.investments
        .where((investment) =>
            investment.accountId != null &&
            matchingCurrencyAccountIds.contains(investment.accountId))
        .toList();
    final periodTxs = allTransactions.where((t) {
      return t.status == 'completed' &&
          matchingCurrencyAccountIds.contains(t.sourceAccountId) &&
          t.date.isAfter(start.subtract(const Duration(seconds: 1))) &&
          t.date.isBefore(end.add(const Duration(seconds: 1)));
    }).toList();

    final income = periodTxs
        .where((t) => t.isIncome || t.isRefund)
        .fold<double>(0.0, (s, t) => s + t.amount);
    final expense = periodTxs
        .where((t) => t.isExpense || t.isReversal)
        .fold<double>(0.0, (s, t) => s + t.amount);

    // Financial Runway
    final daysInPeriod = max(1, end.difference(start).inDays + 1);
    final runway = RunwayMetrics.compute(
      liquidAssets: liquidAssets,
      totalInflow: income,
      totalOutflow: expense,
      daysInPeriod: daysInPeriod,
    );

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF0F172A)
          : const Color(0xFFF8FAFC),
      appBar: AppBar(
        leading: const Padding(
          padding: EdgeInsets.only(left: 16.0),
          child: Center(
            child: AppLogo(size: 32, borderRadius: 8, showShadow: true),
          ),
        ),
        leadingWidth: 52,
        title: const Text(
          'Personal Finance',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.analytics_outlined),
            tooltip: 'Financial Reports',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ReportsScreen()),
              );
            },
          ),
          IconButton(
            icon: Icon(
              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
            tooltip: 'Toggle Theme',
            onPressed: () {
              final newMode = isDark ? ThemeMode.light : ThemeMode.dark;
              ref.read(settingsProvider.notifier).setThemeMode(newMode);
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh financial data',
            onPressed: () {
              ref.invalidate(allTransactionsProvider);
              final (start, end) = _resolveDateRange(_selectedPeriod);
              ref.invalidate(dashboardRemoteProvider(DashboardDateRange(start, end)));
              ref.read(accountProvider.notifier).loadAccounts();
              ref.read(transactionProvider.notifier).loadTransactions();
              ref.read(recurringProvider.notifier).loadRecurring();
              ref.read(investmentProvider.notifier).loadInvestments();
              ref.read(loanProvider.notifier).loadLoans();
              ref.read(goalProvider.notifier).loadGoals();
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(allTransactionsProvider);
          final (start, end) = _resolveDateRange(_selectedPeriod);
          ref.invalidate(dashboardRemoteProvider(DashboardDateRange(start, end)));
          await ref.read(accountProvider.notifier).loadAccounts();
          await ref.read(transactionProvider.notifier).loadTransactions();
          await ref.read(recurringProvider.notifier).loadRecurring();
          await ref.read(investmentProvider.notifier).loadInvestments();
          await ref.read(loanProvider.notifier).loadLoans();
          await ref.read(goalProvider.notifier).loadGoals();
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 18.0),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final isDesktop = width >= 1100;
              final isTablet = width >= 680 && width < 1100;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Dashboard Header Section
                  _buildHeaderSection(isDark),
                  const SizedBox(height: 18),
                  DashboardRemoteSnapshotCard(
                    dateRange: DashboardDateRange(start, end),
                  ),
                  const SizedBox(height: 18),

                  // 2. Top 3 KPI Summary Cards
                  _buildKpiSummaryRow(
                    totalAssets: totalAssets,
                    totalLiabilities: totalLiabilities,
                    netWorth: netWorth,
                    currency: curr,
                    isWide: width >= 700,
                  ),
                  const SizedBox(height: 20),

                  // 3. 6 Visual Overview Cards in Grid
                  _buildVisualCardsGrid(
                    width: width,
                    isDesktop: isDesktop,
                    isTablet: isTablet,
                    netWorth: netWorth,
                    allTransactions: currencyTransactions,
                    curr: curr,
                    income: income,
                    expense: expense,
                    totalBudgeted: budgetState.totalBudgetedForCurrency(currencyCode),
                    totalSpent: budgetState.totalSpentForCurrency(currencyCode),
                    investments: currencyInvestments,
                    totalInvestments: totalInvestments,
                    runway: runway,
                    liquidAssets: liquidAssets,
                    goals: goals,
                    startDate: start,
                    endDate: end,
                  ),
                  const SizedBox(height: 24),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildDataStatus({
    required String title,
    required String message,
    required Widget child,
  }) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dashboard')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 20),
              child,
            ],
          ),
        ),
      ),
    );
  }

  void _reloadDashboardData() {
    ref.invalidate(allTransactionsProvider);
    final (start, end) = _resolveDateRange(_selectedPeriod);
    ref.invalidate(dashboardRemoteProvider(DashboardDateRange(start, end)));
    ref.read(accountProvider.notifier).loadAccounts();
    ref.read(transactionProvider.notifier).loadTransactions();
    ref.read(budgetProvider.notifier).loadBudgets();
    ref.read(investmentProvider.notifier).loadInvestments();
    ref.read(goalProvider.notifier).loadGoals();
  }

  String _currencyCodeForSymbol(String symbol) => const {
    '₹': 'INR',
    r'$': 'USD',
    '€': 'EUR',
    '£': 'GBP',
    '¥': 'JPY',
  }[symbol] ?? '';

  Map<String, double> _localCurrencyMetrics({
    required String currencyCode,
    required List<Account> accounts,
    required List<Investment> investments,
    required List<Loan> loans,
  }) {
    final matchingAccounts = accounts
        .where((account) => account.currency.toUpperCase() == currencyCode)
        .toList();
    final accountIds = matchingAccounts.map((account) => account.id).toSet();
    double assets = 0;
    double liabilities = 0;
    double bank = 0;
    double cash = 0;
    double investmentTotal = 0;

    for (final account in matchingAccounts) {
      final balance = account.currentBalance;
      if (account.isCreditCard) {
        liabilities += balance.abs();
      } else if (account.isLoan) {
        if (account.type.toLowerCase().contains('lent')) {
          assets += balance.abs();
        } else {
          liabilities += balance.abs();
        }
      } else {
        if (balance >= 0) {
          assets += balance;
        } else {
          liabilities += balance.abs();
        }
        final type = account.type.toLowerCase();
        if (type.contains('cash')) {
          cash += balance > 0 ? balance : 0;
        } else if (type.contains('bank') || type.contains('savings') ||
            type.contains('current') || type.contains('salary') ||
            type.contains('upi') || type.contains('wallet')) {
          bank += balance > 0 ? balance : 0;
        } else if (type.contains('fixed') || type.contains('deposit') ||
            type.contains('investment')) {
          investmentTotal += balance > 0 ? balance : 0;
        }
      }
    }

    for (final investment in investments) {
      if (investment.accountId != null && accountIds.contains(investment.accountId)) {
        assets += investment.currentValue;
        investmentTotal += investment.currentValue;
      }
    }
    for (final loan in loans) {
      if (!accountIds.contains(loan.accountId) || loan.status != 'active') continue;
      if (loan.isBorrowed) {
        liabilities += loan.outstandingBalance;
      } else if (loan.isLent) {
        assets += loan.outstandingBalance;
      }
    }

    return {
      'totalAssets': assets,
      'totalLiabilities': liabilities,
      'netWorth': assets - liabilities,
      'totalBank': bank,
      'totalCash': cash,
      'totalInvestments': investmentTotal,
    };
  }

  // =========================================================================
  // HEADER SECTION (Title, Subtitle & Period Dropdown)
  // =========================================================================
  Widget _buildHeaderSection(bool isDark) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 540;

        final titleBlock = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Financial Overview',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'Your complete financial picture at a glance',
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
              ),
            ),
          ],
        );

        final dropdownBlock = Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkCard : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : const Color(0xFFCBD5E1),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(isDark ? 0.2 : 0.02),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _selectedPeriod,
              icon: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: isDark ? Colors.grey[300] : const Color(0xFF475569),
              ),
              borderRadius: BorderRadius.circular(12),
              dropdownColor: isDark ? AppColors.darkCard : Colors.white,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
              items: _periodOptions.map((period) {
                return DropdownMenuItem<String>(
                  value: period,
                  child: Text(period),
                );
              }).toList(),
              onChanged: (val) {
                if (val != null) {
                  setState(() {
                    _selectedPeriod = val;
                  });
                }
              },
            ),
          ),
        );

        if (isNarrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [titleBlock, const SizedBox(height: 12), dropdownBlock],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: titleBlock),
            const SizedBox(width: 12),
            dropdownBlock,
          ],
        );
      },
    );
  }

  // =========================================================================
  // TOP 3 KPI SUMMARY ROW
  // =========================================================================
  Widget _buildKpiSummaryRow({
    required double totalAssets,
    required double totalLiabilities,
    required double netWorth,
    required String currency,
    required bool isWide,
  }) {
    final assetCard = KpiSummaryMetricCard(
      title: 'Total Assets',
      amount: totalAssets,
      currency: currency,
      icon: Icons.account_balance_wallet_outlined,
      accentColor: const Color(0xFF16A34A),
    );

    final liabilityCard = KpiSummaryMetricCard(
      title: 'Total Liabilities',
      amount: totalLiabilities,
      currency: currency,
      icon: Icons.receipt_long_outlined,
      accentColor: const Color(0xFF2563EB),
    );

    final netWorthCard = KpiSummaryMetricCard(
      title: 'Net Worth',
      amount: netWorth,
      currency: currency,
      icon: Icons.shield_outlined,
      accentColor: const Color(0xFF059669),
    );

    if (isWide) {
      return Row(
        children: [
          Expanded(child: assetCard),
          const SizedBox(width: 14),
          Expanded(child: liabilityCard),
          const SizedBox(width: 14),
          Expanded(child: netWorthCard),
        ],
      );
    }

    return Column(
      children: [
        assetCard,
        const SizedBox(height: 10),
        liabilityCard,
        const SizedBox(height: 10),
        netWorthCard,
      ],
    );
  }

  // =========================================================================
  // 6 VISUAL OVERVIEW CARDS IN GRID
  // =========================================================================
  Widget _buildVisualCardsGrid({
    required double width,
    required bool isDesktop,
    required bool isTablet,
    required double netWorth,
    required List<dynamic> allTransactions,
    required String curr,
    required double income,
    required double expense,
    required double totalBudgeted,
    required double totalSpent,
    required List<dynamic> investments,
    required double totalInvestments,
    required RunwayMetrics runway,
    required double liquidAssets,
    required List<dynamic> goals,
    required DateTime startDate,
    required DateTime endDate,
  }) {
    const double cardHeight = 290.0;

    final cards = [
      NetWorthGrowthCard(
        currentNetWorth: netWorth,
        transactions: allTransactions.cast(),
        currency: curr,
        height: cardHeight,
        startDate: startDate,
        endDate: endDate,
      ),
      IncomeVsExpenseDonutCard(
        income: income,
        expense: expense,
        currency: curr,
        height: cardHeight,
      ),
      BudgetProgressCard(
        totalBudgeted: totalBudgeted,
        totalSpent: totalSpent,
        currency: curr,
        height: cardHeight,
      ),
      InvestmentPortfolioCard(
        investments: investments.cast(),
        totalInvestmentsValuation: totalInvestments,
        currency: curr,
        height: cardHeight,
        startDate: startDate,
        endDate: endDate,
      ),
      FinancialRunwayCard(
        runwayDays: runway.runwayDays,
        isInfiniteRunway: runway.isInfiniteRunway,
        avgMonthlyOutflow: runway.avgMonthlyOutflow,
        liquidAssets: liquidAssets,
        currency: curr,
        height: cardHeight,
      ),
      SavingsGoalCard(goals: goals.cast(), currency: curr, height: cardHeight),
    ];

    final int crossAxisCount;
    if (isDesktop) {
      crossAxisCount = 3;
    } else if (isTablet) {
      crossAxisCount = 2;
    } else {
      crossAxisCount = 1;
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisExtent: cardHeight,
        crossAxisSpacing: 14.0,
        mainAxisSpacing: 14.0,
      ),
      itemCount: cards.length,
      itemBuilder: (context, index) => cards[index],
    );
  }
}
