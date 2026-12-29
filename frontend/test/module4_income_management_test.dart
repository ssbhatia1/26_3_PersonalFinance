import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';
import 'package:personal_finance/features/transactions/data/repositories/transaction_repository.dart';
import 'package:personal_finance/features/transactions/presentation/screens/transaction_form_screen.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<AppDatabase> seedIncomeDb({bool registerTearDown = true}) async {
    final appDb = AppDatabase.inMemory();
    if (registerTearDown) {
      addTearDown(appDb.close);
    }
    final db = await appDb.database;
    const now = '2026-12-28T00:00:00.000Z';

    await db.insert(DatabaseTables.users, {
      'id': 'u1',
      'username': 'inc_u1',
      'full_name': 'Income User',
      'email': 'u1@income.test',
      'password_hash': 'h_u1',
      'salt': 's_u1',
      'created_at': now,
      'updated_at': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_inr',
      'user_id': 'u1',
      'account_token': 'tok_inr',
      'name': 'Salary INR',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 1000.0,
      'current_balance': 1000.0,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_jpy',
      'user_id': 'u1',
      'account_token': 'tok_jpy',
      'name': 'Tokyo JPY',
      'type': 'bank',
      'currency': 'JPY',
      'opening_balance': 5000.0,
      'current_balance': 5000.0,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.categories, {
      'id': 'cat_salary',
      'name': 'Salary',
      'type': 'income',
      'icon': 'payments',
      'color': '#10B981',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.categories, {
      'id': 'cat_food',
      'name': 'Food',
      'type': 'expense',
      'icon': 'restaurant',
      'color': '#EF4444',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    return appDb;
  }

  test(
    'income create, update, and delete update account balance and enqueue sync outbox',
    () async {
      final appDb = await seedIncomeDb();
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

      final repo = TransactionRepository(appDb);
      final created = TransactionModel(
        id: 'inc_1',
        sourceAccountId: 'acc_inr',
        categoryId: 'cat_salary',
        type: 'income',
        amount: 2500.50,
        date: DateTime(2026, 12, 28),
        description: 'December Salary',
        payeePayer: 'Acme Corp',
        status: 'completed',
        createdAt: DateTime.utc(2026, 12, 28),
        updatedAt: DateTime.utc(2026, 12, 28),
      );
      await repo.createTransaction(created);

      var accRows = await db.query(
        DatabaseTables.accounts,
        where: 'id = ?',
        whereArgs: ['acc_inr'],
      );
      expect((accRows.first['current_balance'] as num).toDouble(), 3500.50);

      final updated = created.copyWith(amount: 3000.00);
      await repo.updateTransaction(updated);

      accRows = await db.query(
        DatabaseTables.accounts,
        where: 'id = ?',
        whereArgs: ['acc_inr'],
      );
      expect((accRows.first['current_balance'] as num).toDouble(), 4000.00);

      await repo.deleteTransaction('inc_1');

      accRows = await db.query(
        DatabaseTables.accounts,
        where: 'id = ?',
        whereArgs: ['acc_inr'],
      );
      expect((accRows.first['current_balance'] as num).toDouble(), 1000.0);

      final outboxRows = await db.query(
        'sync_outbox',
        where: 'owner_id = ? AND entity_type = ? AND entity_id = ?',
        whereArgs: ['u1', 'transaction', 'inc_1'],
      );
      expect(
        outboxRows.map((r) => r['operation']).toList(),
        ['create', 'update', 'delete'],
      );
    },
  );

  test(
    'income enforces income category type and currency decimal precision',
    () async {
      final appDb = await seedIncomeDb();
      final repo = TransactionRepository(appDb);

      await expectLater(
        repo.createTransaction(
          TransactionModel(
            id: 'inc_bad_cat',
            sourceAccountId: 'acc_inr',
            categoryId: 'cat_food',
            type: 'income',
            amount: 500.0,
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
            id: 'inc_bad_jpy',
            sourceAccountId: 'acc_jpy',
            categoryId: 'cat_salary',
            type: 'income',
            amount: 500.5,
            date: DateTime(2026, 12, 28),
            createdAt: DateTime.utc(2026, 12, 28),
            updatedAt: DateTime.utc(2026, 12, 28),
          ),
        ),
        throwsArgumentError,
      );
    },
  );

  testWidgets('TransactionFormScreen income tab renders income affordances', (
    tester,
  ) async {
    late AppDatabase appDb;
    await tester.runAsync(() async {
      appDb = await seedIncomeDb(registerTearDown: false);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(appDb)],
        child: const MaterialApp(
          home: Scaffold(body: TransactionFormScreen(initialTabIndex: 1)),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pump();

    expect(find.text('Income'), findsWidgets);
    expect(find.text('Payer'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
    await tester.runAsync(() => appDb.close());
  });
}
