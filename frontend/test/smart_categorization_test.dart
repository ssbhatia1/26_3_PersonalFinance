import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/features/smart_categorization/data/categorization_rule.dart';
import 'package:personal_finance/features/smart_categorization/data/categorization_service.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';

void main() {
  test('categorization only suggests reviewable expense matches', () {
    final now = DateTime.now();
    final transactions = [
      TransactionModel(
        id: 'expense',
        sourceAccountId: 'account',
        type: 'expense',
        amount: 500,
        description: 'Metro grocery market',
        date: now,
        createdAt: now,
        updatedAt: now,
      ),
      TransactionModel(
        id: 'income',
        sourceAccountId: 'account',
        type: 'income',
        amount: 500,
        description: 'Grocery salary',
        date: now,
        createdAt: now,
        updatedAt: now,
      ),
    ];
    final rules = [
      CategorizationRule(
        id: 'rule',
        ownerId: 'owner',
        keyword: 'grocery',
        categoryId: 'food',
        priority: 100,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      ),
    ];

    final suggestions = CategorizationService.suggest(transactions, rules);

    expect(suggestions, hasLength(1));
    expect(suggestions.single.categoryId, 'food');
    expect(suggestions.single.confidence, 0.85);
  });
}
