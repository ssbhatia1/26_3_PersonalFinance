import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/features/accounts/presentation/providers/account_provider.dart';
import 'package:personal_finance/features/budgets/presentation/providers/budget_provider.dart';
import 'package:personal_finance/features/financial_goals/presentation/providers/goal_provider.dart';
import 'package:personal_finance/features/financial_goals/data/models/financial_goal.dart';
import 'package:personal_finance/features/investments/presentation/providers/investment_provider.dart';
import 'package:personal_finance/features/recurring_transactions/presentation/providers/recurring_provider.dart';
import 'package:personal_finance/features/recurring_transactions/data/models/recurring_transaction.dart';
import 'package:personal_finance/features/settings/presentation/providers/settings_provider.dart';
import 'package:personal_finance/features/dashboard/presentation/screens/dashboard_screen.dart';
import 'package:personal_finance/features/transactions/presentation/providers/transaction_provider.dart';

void main() {
  testWidgets('DashboardScreen shows an empty state without invented metrics', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountProvider.overrideWith(_EmptyAccountNotifier.new),
          transactionProvider.overrideWith(_EmptyTransactionNotifier.new),
          allTransactionsProvider.overrideWith((ref) async => []),
          budgetProvider.overrideWith(_EmptyBudgetNotifier.new),
          investmentProvider.overrideWith(_EmptyInvestmentNotifier.new),
          goalProvider.overrideWith(_EmptyGoalNotifier.new),
          recurringProvider.overrideWith(_EmptyRecurringNotifier.new),
          settingsProvider.overrideWith(_TestSettingsNotifier.new),
        ],
        child: const MaterialApp(home: DashboardScreen()),
      ),
    );

    await tester.pump();

    // 1. Verify the empty state and prevent zero-valued placeholder metrics.
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Your finances start here'), findsOneWidget);
    expect(find.text('Add account'), findsOneWidget);
    expect(find.text('Total Balance'), findsNothing);
    expect(find.text('Total Inflow'), findsNothing);
    expect(find.text('Total Outflow'), findsNothing);
  });

  testWidgets(
    'DashboardScreen renders without overflow on compact mobile screen (360x640)',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            accountProvider.overrideWith(_EmptyAccountNotifier.new),
            transactionProvider.overrideWith(_EmptyTransactionNotifier.new),
            allTransactionsProvider.overrideWith((ref) async => []),
            budgetProvider.overrideWith(_EmptyBudgetNotifier.new),
            investmentProvider.overrideWith(_EmptyInvestmentNotifier.new),
            goalProvider.overrideWith(_EmptyGoalNotifier.new),
            recurringProvider.overrideWith(_EmptyRecurringNotifier.new),
            settingsProvider.overrideWith(_TestSettingsNotifier.new),
          ],
          child: const MaterialApp(home: DashboardScreen()),
        ),
      );

      await tester.pump();

      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Your finances start here'), findsOneWidget);
      expect(find.text('Add account'), findsOneWidget);
    },
  );
}

class _EmptyAccountNotifier extends AccountNotifier {
  @override
  AccountState build() => const AccountState();
}

class _EmptyTransactionNotifier extends TransactionNotifier {
  @override
  TransactionState build() => const TransactionState();
}

class _EmptyBudgetNotifier extends BudgetNotifier {
  @override
  BudgetState build() => BudgetState(selectedMonth: DateTime.now());
}

class _EmptyInvestmentNotifier extends InvestmentNotifier {
  @override
  InvestmentState build() => const InvestmentState();
}

class _EmptyGoalNotifier extends GoalNotifier {
  @override
  AsyncValue<List<FinancialGoal>> build() => const AsyncValue.data([]);
}

class _EmptyRecurringNotifier extends RecurringNotifier {
  @override
  AsyncValue<List<RecurringTransaction>> build() => const AsyncValue.data([]);

  @override
  Future<int> processDue() async => 0;
}

class _TestSettingsNotifier extends SettingsNotifier {
  @override
  SettingsState build() => const SettingsState();
}
