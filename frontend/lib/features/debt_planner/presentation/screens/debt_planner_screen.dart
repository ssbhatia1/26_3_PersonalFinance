import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../accounts/data/models/account_validation.dart';
import '../../data/models/debt_plan.dart';
import '../providers/debt_planner_provider.dart';

class DebtPlannerScreen extends ConsumerStatefulWidget {
  const DebtPlannerScreen({super.key});

  @override
  ConsumerState<DebtPlannerScreen> createState() => _DebtPlannerScreenState();
}

class _DebtPlannerScreenState extends ConsumerState<DebtPlannerScreen> {
  final _extraController = TextEditingController(text: '0');
  String? _inputError;

  @override
  void dispose() {
    _extraController.dispose();
    super.dispose();
  }

  void _applyExtraPayment() {
    final parsed = double.tryParse(_extraController.text.trim());
    if (parsed == null || !parsed.isFinite || parsed < 0) {
      setState(() => _inputError = 'Enter a non-negative payment amount.');
      return;
    }
    setState(() => _inputError = null);
    ref.read(debtPlannerProvider.notifier).setExtraMonthlyPayment(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final planner = ref.watch(debtPlannerProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Debt Optimization Planner'),
        actions: [
          IconButton(
            tooltip: 'Recalculate plans',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.read(debtPlannerProvider.notifier).loadPlans(),
          ),
        ],
      ),
      body: planner.isLoading && planner.plans.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : planner.error != null && planner.plans.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Could not load debt planner: ${planner.error}'),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: () =>
                          ref.read(debtPlannerProvider.notifier).loadPlans(),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.analytics_outlined,
                              color: AppColors.primary,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Hypothetical Payoff Simulator (Snowball vs Avalanche)',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Uses recorded balances and APRs with stored or labeled estimated minimum payments. '
                          'Amounts remain separated by account currency.',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _extraController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: InputDecoration(
                                  labelText:
                                      'Optional Extra Monthly Payment (Hypothetical)',
                                  errorText: _inputError,
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            FilledButton(
                              onPressed: _applyExtraPayment,
                              child: const Text('Simulate'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Applied separately within each currency plan; no currency conversion is performed.',
                          style: TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (planner.plans.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Icon(
                            Icons.handshake_outlined,
                            size: 48,
                            color: Colors.grey,
                          ),
                          SizedBox(height: 12),
                          Text(
                            'No Loans Recorded Yet',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Add a loan in Loans & Debts to view consolidated debt totals and Avalanche vs Snowball simulations.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  for (final plan in planner.plans)
                    _CurrencyPlanCard(plan: plan, isDark: isDark),
              ],
            ),
    );
  }
}

class _CurrencyPlanCard extends StatelessWidget {
  final CurrencyDebtPlan plan;
  final bool isDark;

  const _CurrencyPlanCard({required this.plan, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final symbol = switch (plan.currencyCode.toUpperCase()) {
      'INR' => 'â‚¹',
      'USD' => '\$',
      'EUR' => 'â‚¬',
      'GBP' => 'Â£',
      'JPY' => 'Â¥',
      _ => '${plan.currencyCode} ',
    };
    final digits = AccountValidation.decimalDigitsForCurrency(
      plan.currencyCode,
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Chip(label: Text(plan.currencyCode)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Outstanding Debt: ${CurrencyFormatter.format(plan.totalBorrowedOutstanding, symbol: symbol, decimalDigits: digits)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Active Borrowed: ${plan.activeBorrowedCount} â€¢ Active Lent: ${plan.activeLentCount} '
              '(${CurrencyFormatter.format(plan.totalLentReceivable, symbol: symbol, decimalDigits: digits)}) â€¢ Closed: ${plan.closedCount}',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const Divider(height: 20),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.primary.withAlpha(20),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.lightbulb_outline,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      plan.recommendationReason,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (plan.baseline != null &&
                plan.avalanche != null &&
                plan.snowball != null) ...[
              const SizedBox(height: 14),
              const Text(
                'Strategy Comparison (Hypothetical)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const SizedBox(height: 8),
              _strategyTile(
                'Minimums Baseline',
                plan.baseline!,
                symbol,
                digits,
                plan.loans,
              ),
              _strategyTile(
                'Avalanche (Highest APR First)',
                plan.avalanche!,
                symbol,
                digits,
                plan.loans,
              ),
              _strategyTile(
                'Snowball (Smallest Balance First)',
                plan.snowball!,
                symbol,
                digits,
                plan.loans,
              ),
            ],
            if (plan.excludedFromOptimization.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'Excluded From Simulation (Unsupported / Non-Amortizing)',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: AppColors.warning,
                ),
              ),
              const SizedBox(height: 6),
              for (final item in plan.excludedFromOptimization)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    'â€¢ ${item.borrowerLenderName}: ${item.exclusionReason ?? 'Insufficient data'}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Loan Breakdown',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 6),
            for (final loan in plan.loans)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${loan.borrowerLenderName} (${loan.loanType.toUpperCase()} â€¢ ${loan.status})',
                ),
                subtitle: Text(
                  'APR ${loan.interestRate.toStringAsFixed(2)}% â€¢ Min EMI ${CurrencyFormatter.format(loan.minimumMonthlyPayment, symbol: symbol, decimalDigits: digits)} '
                  '(${loan.minimumPaymentSource}) â€¢ Repayments: ${loan.repaymentCount}',
                ),
                trailing: Text(
                  CurrencyFormatter.format(
                    loan.outstandingBalance,
                    symbol: symbol,
                    decimalDigits: digits,
                  ),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            const SizedBox(height: 8),
            const Text(
              'Assumptions & Limitations',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
            ),
            for (final note in plan.assumptions)
              Text(
                'â€¢ $note',
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
          ],
        ),
      ),
    );
  }

  Widget _strategyTile(
    String label,
    DebtStrategyResult result,
    String symbol,
    int digits,
    List<DebtLoanSummary> loans,
  ) {
    final lenderById = {
      for (final loan in loans) loan.loanId: loan.borrowerLenderName,
    };
    final payoffNames = result.payoffOrder
        .map((loanId) => lenderById[loanId] ?? loanId)
        .toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.withAlpha(70)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  result.completedWithinHorizon
                      ? 'Projected payoff in ${result.totalMonths} months'
                      : 'Not paid off within the ${result.totalMonths}-month simulation horizon',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 4),
                Text(
                  'Principal paid: ${CurrencyFormatter.format(result.totalPrincipalPaid, symbol: symbol, decimalDigits: digits)}  •  '
                  'Interest: ${CurrencyFormatter.format(result.totalInterestPaid, symbol: symbol, decimalDigits: digits)}  •  '
                  'Total paid: ${CurrencyFormatter.format(result.totalPaid, symbol: symbol, decimalDigits: digits)}',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
                if (result.interestSavedVsBaseline > 0) ...[
                  const SizedBox(height: 3),
                  Text(
                    'Projected interest saved vs baseline: ${CurrencyFormatter.format(result.interestSavedVsBaseline, symbol: symbol, decimalDigits: digits)}',
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ],
                if (payoffNames.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    'Loans paid off in order: ${payoffNames.join(' → ')}',
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ],
              ],
            ),
          ),
          if (!result.completedWithinHorizon)
            const Chip(label: Text('Horizon reached')),
        ],
      ),
    );
  }
}
