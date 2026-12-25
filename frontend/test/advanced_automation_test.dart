import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/features/advanced_automation/data/automation_rule.dart';
import 'package:personal_finance/features/advanced_automation/data/automation_service.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';

void main() {
  test('automation dry run is threshold bounded and does not mutate', () {
    final now = DateTime.now();
    final rule = AutomationRule(
      id: 'rule',
      ownerId: 'owner',
      name: 'Large expense',
      triggerType: 'expense_over',
      threshold: 1000,
      actionType: 'flag_for_review',
      isActive: true,
      createdAt: now,
    );
    final transactions = [
      TransactionModel(
        id: 'over',
        sourceAccountId: 'account',
        type: 'expense',
        amount: 1500,
        date: now,
        createdAt: now,
        updatedAt: now,
      ),
      TransactionModel(
        id: 'under',
        sourceAccountId: 'account',
        type: 'expense',
        amount: 500,
        date: now,
        createdAt: now,
        updatedAt: now,
      ),
    ];

    final matches = AutomationService.dryRun(rule, transactions);

    expect(matches.map((tx) => tx.id), ['over']);
  });
}
