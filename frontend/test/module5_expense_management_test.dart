import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/budgets/data/models/budget.dart';
import 'package:personal_finance/features/budgets/data/repositories/budget_repository.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';
import 'package:personal_finance/features/transactions/data/repositories/transaction_repository.dart';
import 'package:personal_finance/features/transactions/presentation/screens/transaction_form_screen.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<AppDatabase> seedExpenseDb({bool registerTearDown = true}) async {
    final appDb = AppDatabase.inMemory();
    if (registerTearDown) {
      addTearDown(appDb.close);
    }
    final db = await appDb.database;
    const now = '2026-12-28T00:00:00.000Z';

    await db.insert(DatabaseTables.users, {
      'id': 'u1',
      'username': 'exp_u1',
      'full_name': 'Expense User',
      'email': 'u1@expense.test',
      'password_hash': 'h_u1',
      'salt': 's_u1',
      'created_at': now,
      'updated_at': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_inr',
      'user_id': 'u1',
      'account_token': 'tok_inr',
      'name': 'Wallet INR',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 5000.0,
      'current_balance': 5000.0,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_jpy',
      'user_id': 'u1',
      'account_token': 'tok_jpy',
      'name': 'Tokyo JPY',
      'type': 'cash',
      'currency': 'JPY',
      'opening_balance': 10000.0,
      'current_balance': 10000.0,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.categories, {
      'id': 'cat_food',
      'name': 'Food',
      'type': 'expense',
      'icon': 'restaurant',
      'color': '#EF4444',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.categories, {
      'id': 'cat_salary',
      'name': 'Salary',
      'type': 'income',
      'icon': 'payments',
      'color': '#10B981',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    return appDb;
  }

  test(
    'expense create/update/delete, pending status, budget utilization, and report totals match',
    () async {
      final appDb = await seedExpenseDb();
      final db = await appDb.database;
      const now = '2026-12-28T00:00:00.000Z';

      await db.insert('devices', {
        'id': 'dev_u1',
        'owner_id': 'u1',
        'display_name': 'Test Device',
        'platform': 'windows',
        'created_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await db.insert('sync_account_links', {
        'local_owner_id': 'u1',
        'remote_owner_id': 'remote_u1',
        'device_id': 'dev_u1',
        'last_pulled_revision': 0,
        'linked_at': now,
        'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);

      final txRepo = TransactionRepository(appDb);
      final budgetRepo = BudgetRepository(appDb);

      await budgetRepo.createBudget(
        Budget(
          id: 'b_food',
          ownerId: 'u1',
          categoryId: 'cat_food',
          scope: 'category',
          currencyCode: 'INR',
          amountLimit: 1000.0,
          startDate: DateTime(2026, 12, 1),
          endDate: DateTime(2026, 12, 31, 23, 59, 59),
        ),
      );

      final completedExpense = TransactionModel(
        id: 'exp_1',
        sourceAccountId: 'acc_inr',
        categoryId: 'cat_food',
        type: 'expense',
        amount: 250.50,
        date: DateTime(2026, 12, 15),
        description: 'Lunch',
        payeePayer: 'Cafe',
        status: 'completed',
        createdAt: DateTime.utc(2026, 12, 15),
        updatedAt: DateTime.utc(2026, 12, 15),
      );
      await txRepo.createTransaction(completedExpense);

      final pendingExpense = TransactionModel(
        id: 'exp_pending',
        sourceAccountId: 'acc_inr',
        categoryId: 'cat_food',
        type: 'expense',
        amount: 100.00,
        date: DateTime(2026, 12, 16),
        description: 'Pending Order',
        status: 'pending',
        createdAt: DateTime.utc(2026, 12, 16),
        updatedAt: DateTime.utc(2026, 12, 16),
      );
      await txRepo.createTransaction(pendingExpense);

      // Account balance reflects only completed expense
      var accRows = await db.query(
        DatabaseTables.accounts,
        where: 'id = ?',
        whereArgs: ['acc_inr'],
      );
      expect((accRows.first['current_balance'] as num).toDouble(), 4749.50);

      // Budget utilization & report totals reflect only completed expense
      final budgets = await budgetRepo.getBudgetsForMonth(DateTime(2026, 12));
      expect(budgets.single.spentAmount, 250.50);

      final cashFlow = await txRepo.getMonthlyTrends(
        monthsCount: 1,
        startDate: DateTime(2026, 12, 1),
        endDate: DateTime(2026, 12, 31, 23, 59, 59),
        userId: 'u1',
        currencyCode: 'INR',
      );
      expect(cashFlow.single['expense'], 250.50);

      // Update & delete completed expense
      await txRepo.updateTransaction(completedExpense.copyWith(amount: 400.00));
      expect(
        (await budgetRepo.getBudgetsForMonth(DateTime(2026, 12)))
            .single
            .spentAmount,
        400.00,
      );

      await txRepo.deleteTransaction('exp_1');
      accRows = await db.query(
        DatabaseTables.accounts,
        where: 'id = ?',
        whereArgs: ['acc_inr'],
      );
      expect((accRows.first['current_balance'] as num).toDouble(), 5000.0);

      final outboxRows = await db.query(
        'sync_outbox',
        where: 'owner_id = ? AND entity_type = ? AND entity_id = ?',
        whereArgs: ['u1', 'transaction', 'exp_1'],
      );
      expect(
        outboxRows.map((r) => r['operation']).toList(),
        ['create', 'update', 'delete'],
      );
    },
  );

  test(
    'expense enforces expense category type and currency decimal precision',
    () async {
      final appDb = await seedExpenseDb();
      final repo = TransactionRepository(appDb);

      await expectLater(
        repo.createTransaction(
          TransactionModel(
            id: 'exp_bad_cat',
            sourceAccountId: 'acc_inr',
            categoryId: 'cat_salary',
            type: 'expense',
            amount: 100.0,
            date: DateTime(2026, 12, 28),
            createdAt: DateTime.utc(2026, 12, 28),
            updatedAt: DateTime.utc(2026, 12, 28),
          ),
        ),
        throwsArgumentError,
      );

      await expectLater(
        repo.createTransaction(
          TransactionModel(
            id: 'exp_bad_jpy',
            sourceAccountId: 'acc_jpy',
            categoryId: 'cat_food',
            type: 'expense',
            amount: 150.25,
            date: DateTime(2026, 12, 28),
            createdAt: DateTime.utc(2026, 12, 28),
            updatedAt: DateTime.utc(2026, 12, 28),
          ),
        ),
        throwsArgumentError,
      );
    },
  );

  testWidgets('TransactionFormScreen expense tab renders expense affordances', (
    tester,
  ) async {
    late AppDatabase appDb;
    await tester.runAsync(() async {
      appDb = await seedExpenseDb(registerTearDown: false);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(appDb)],
        child: const MaterialApp(
          home: Scaffold(body: TransactionFormScreen(initialTabIndex: 0)),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pump();

    expect(find.text('Expense'), findsWidgets);
    expect(find.text('Payee / Merchant'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
    await tester.runAsync(() => appDb.close());
  });
}
