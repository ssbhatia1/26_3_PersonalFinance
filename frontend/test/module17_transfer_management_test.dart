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

  Future<AppDatabase> seedTransferDb({bool registerTearDown = true}) async {
    final appDb = AppDatabase.inMemory();
    if (registerTearDown) {
      addTearDown(appDb.close);
    }
    final db = await appDb.database;
    const now = '2026-12-28T00:00:00.000Z';

    for (final id in ['u1', 'u2']) {
      await db.insert(DatabaseTables.users, {
        'id': id,
        'username': 'tr_$id',
        'full_name': 'User $id',
        'email': '$id@transfer.test',
        'password_hash': 'h_$id',
        'salt': 's_$id',
        'created_at': now,
        'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_u1_a',
      'user_id': 'u1',
      'account_token': 'tok_a',
      'name': 'Checking INR',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 5000.0,
      'current_balance': 5000.0,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_u1_b',
      'user_id': 'u1',
      'account_token': 'tok_b',
      'name': 'Savings INR',
      'type': 'savings',
      'currency': 'INR',
      'opening_balance': 2000.0,
      'current_balance': 2000.0,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_u1_usd',
      'user_id': 'u1',
      'account_token': 'tok_usd',
      'name': 'Travel USD',
      'type': 'bank',
      'currency': 'USD',
      'opening_balance': 500.0,
      'current_balance': 500.0,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_u1_archived',
      'user_id': 'u1',
      'account_token': 'tok_arch',
      'name': 'Closed INR',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 100.0,
      'current_balance': 100.0,
      'status': 'archived',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_u2_inr',
      'user_id': 'u2',
      'account_token': 'tok_u2',
      'name': 'U2 INR',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 1000.0,
      'current_balance': 1000.0,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    return appDb;
  }

  test(
    'same-currency transfer create/update/delete updates both accounts atomically and enqueues outbox',
    () async {
      final appDb = await seedTransferDb();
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
      final tx = TransactionModel(
        id: 'tr_1',
        sourceAccountId: 'acc_u1_a',
        destinationAccountId: 'acc_u1_b',
        type: 'transfer',
        amount: 1250.50,
        date: DateTime(2026, 12, 28),
        description: 'Monthly Savings',
        status: 'completed',
        createdAt: DateTime.utc(2026, 12, 28),
        updatedAt: DateTime.utc(2026, 12, 28),
      );
      await repo.createTransaction(tx);

      Future<double> bal(String id) async {
        final rows = await db.query(
          DatabaseTables.accounts,
          columns: ['current_balance'],
          where: 'id = ?',
          whereArgs: [id],
        );
        return (rows.first['current_balance'] as num).toDouble();
      }

      expect(await bal('acc_u1_a'), 3749.50);
      expect(await bal('acc_u1_b'), 3250.50);

      // Pending transfer does not alter balances
      await repo.createTransaction(
        TransactionModel(
          id: 'tr_pending',
          sourceAccountId: 'acc_u1_a',
          destinationAccountId: 'acc_u1_b',
          type: 'transfer',
          amount: 500.0,
          date: DateTime(2026, 12, 28),
          status: 'pending',
          createdAt: DateTime.utc(2026, 12, 28),
          updatedAt: DateTime.utc(2026, 12, 28),
        ),
      );
      expect(await bal('acc_u1_a'), 3749.50);
      expect(await bal('acc_u1_b'), 3250.50);

      await repo.updateTransaction(tx.copyWith(amount: 1000.00));
      expect(await bal('acc_u1_a'), 4000.00);
      expect(await bal('acc_u1_b'), 3000.00);

      await repo.deleteTransaction('tr_1');
      expect(await bal('acc_u1_a'), 5000.00);
      expect(await bal('acc_u1_b'), 2000.00);

      final outboxRows = await db.query(
        'sync_outbox',
        where: 'owner_id = ? AND entity_type = ? AND entity_id = ?',
        whereArgs: ['u1', 'transaction', 'tr_1'],
      );
      expect(
        outboxRows.map((r) => r['operation']).toList(),
        ['create', 'update', 'delete'],
      );
    },
  );

  test(
    'rejects same-account, cross-currency, cross-user, and inactive-account transfers without mutating balances',
    () async {
      final appDb = await seedTransferDb();
      final db = await appDb.database;
      final repo = TransactionRepository(appDb);

      await expectLater(
        repo.createTransaction(
          TransactionModel(
            id: 'tr_same',
            sourceAccountId: 'acc_u1_a',
            destinationAccountId: 'acc_u1_a',
            type: 'transfer',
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
            id: 'tr_cross_fx',
            sourceAccountId: 'acc_u1_a',
            destinationAccountId: 'acc_u1_usd',
            type: 'transfer',
            amount: 100.0,
            date: DateTime(2026, 12, 28),
            createdAt: DateTime.utc(2026, 12, 28),
            updatedAt: DateTime.utc(2026, 12, 28),
          ),
        ),
        throwsStateError,
      );

      await expectLater(
        repo.createTransaction(
          TransactionModel(
            id: 'tr_cross_user',
            sourceAccountId: 'acc_u1_a',
            destinationAccountId: 'acc_u2_inr',
            type: 'transfer',
            amount: 100.0,
            date: DateTime(2026, 12, 28),
            createdAt: DateTime.utc(2026, 12, 28),
            updatedAt: DateTime.utc(2026, 12, 28),
          ),
        ),
        throwsStateError,
      );

      await expectLater(
        repo.createTransaction(
          TransactionModel(
            id: 'tr_archived',
            sourceAccountId: 'acc_u1_a',
            destinationAccountId: 'acc_u1_archived',
            type: 'transfer',
            amount: 100.0,
            date: DateTime(2026, 12, 28),
            createdAt: DateTime.utc(2026, 12, 28),
            updatedAt: DateTime.utc(2026, 12, 28),
          ),
        ),
        throwsStateError,
      );

      final rows = await db.query(
        DatabaseTables.accounts,
        columns: ['current_balance'],
        where: 'id = ?',
        whereArgs: ['acc_u1_a'],
      );
      expect((rows.first['current_balance'] as num).toDouble(), 5000.0);
    },
  );

  testWidgets('TransactionFormScreen transfer tab renders transfer affordances', (
    tester,
  ) async {
    late AppDatabase appDb;
    await tester.runAsync(() async {
      appDb = await seedTransferDb(registerTearDown: false);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(appDb)],
        child: const MaterialApp(
          home: Scaffold(body: TransactionFormScreen(initialTabIndex: 2)),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pump();

    expect(find.text('Transfer'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
    await tester.runAsync(() => appDb.close());
  });
}
