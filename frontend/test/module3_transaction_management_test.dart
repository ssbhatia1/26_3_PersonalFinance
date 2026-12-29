import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';
import 'package:personal_finance/features/transactions/data/repositories/transaction_repository.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<AppDatabase> seedAccounts() async {
    final appDb = AppDatabase.inMemory();
    final db = await appDb.database;
    const now = '2026-12-28T00:00:00.000Z';

    for (final id in ['u1', 'u2']) {
      await db.insert(DatabaseTables.users, {
        'id': id,
        'username': 'tx_$id',
        'full_name': 'User $id',
        'email': '$id@tx.test',
        'password_hash': 'h_$id',
        'salt': 's_$id',
        'created_at': now,
        'updated_at': now,
      });
    }

    await db.insert(DatabaseTables.accounts, {
      'id': 'a1_inr',
      'user_id': 'u1',
      'account_token': 'tok1',
      'name': 'U1 INR',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 1000.0,
      'current_balance': 1000.0,
      'status': 'active',
      'is_deleted': 0,
    });
    await db.insert(DatabaseTables.accounts, {
      'id': 'a1_archived',
      'user_id': 'u1',
      'account_token': 'tok2',
      'name': 'U1 Archived',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 500.0,
      'current_balance': 500.0,
      'status': 'archived',
      'is_deleted': 0,
    });
    await db.insert(DatabaseTables.accounts, {
      'id': 'a2_inr',
      'user_id': 'u2',
      'account_token': 'tok3',
      'name': 'U2 INR',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 1000.0,
      'current_balance': 1000.0,
      'status': 'active',
      'is_deleted': 0,
    });
    await db.insert(DatabaseTables.categories, {
      'id': 'cat_food',
      'name': 'Food',
      'type': 'expense',
      'icon': 'restaurant',
      'color': '#FF0000',
    });
    return appDb;
  }

  test('enforces type/status/category/active-account validation and rejects updating soft-deleted rows', () async {
    final appDb = await seedAccounts();
    try {
      final repo = TransactionRepository(appDb);
      final now = DateTime(2026, 12, 28, 10, 0);

      // Invalid type rejected
      await expectLater(
        repo.createTransaction(
          TransactionModel(
            id: 'tx_bad_type',
            sourceAccountId: 'a1_inr',
            type: 'invalid_type',
            amount: 100,
            date: now,
            createdAt: now,
            updatedAt: now,
          ),
        ),
        throwsArgumentError,
      );

      // Invalid status rejected
      await expectLater(
        repo.createTransaction(
          TransactionModel(
            id: 'tx_bad_status',
            sourceAccountId: 'a1_inr',
            type: 'expense',
            status: 'unknown_status',
            amount: 100,
            date: now,
            createdAt: now,
            updatedAt: now,
          ),
        ),
        throwsArgumentError,
      );

      // Missing category rejected
      await expectLater(
        repo.createTransaction(
          TransactionModel(
            id: 'tx_bad_cat',
            sourceAccountId: 'a1_inr',
            type: 'expense',
            categoryId: 'missing_category',
            amount: 100,
            date: now,
            createdAt: now,
            updatedAt: now,
          ),
        ),
        throwsStateError,
      );

      // Archived account rejected
      await expectLater(
        repo.createTransaction(
          TransactionModel(
            id: 'tx_arch',
            sourceAccountId: 'a1_archived',
            type: 'expense',
            amount: 100,
            date: now,
            createdAt: now,
            updatedAt: now,
          ),
        ),
        throwsStateError,
      );

      // Cross-user transfer rejected
      await expectLater(
        repo.createTransaction(
          TransactionModel(
            id: 'tx_cross',
            sourceAccountId: 'a1_inr',
            destinationAccountId: 'a2_inr',
            type: 'transfer',
            amount: 100,
            date: now,
            createdAt: now,
            updatedAt: now,
          ),
        ),
        throwsStateError,
      );

      // Valid create -> soft delete -> subsequent update must fail cleanly
      final valid = TransactionModel(
        id: 'tx_valid',
        sourceAccountId: 'a1_inr',
        type: 'expense',
        categoryId: 'cat_food',
        amount: 200,
        date: now,
        status: 'completed',
        createdAt: now,
        updatedAt: now,
      );
      await repo.createTransaction(valid);
      await repo.deleteTransaction('tx_valid');

      await expectLater(
        repo.updateTransaction(
          TransactionModel(
            id: 'tx_valid',
            sourceAccountId: 'a1_inr',
            type: 'expense',
            categoryId: 'cat_food',
            amount: 300,
            date: now,
            status: 'completed',
            createdAt: now,
            updatedAt: now,
          ),
        ),
        throwsStateError,
      );
    } finally {
      await appDb.close();
    }
  });

  test('pending transactions do not alter balance until completed and filter queries isolate users', () async {
    final appDb = await seedAccounts();
    try {
      final db = await appDb.database;
      final repo = TransactionRepository(appDb);
      final now = DateTime(2026, 12, 28, 10, 0);

      await repo.createTransaction(
        TransactionModel(
          id: 'tx_pending',
          sourceAccountId: 'a1_inr',
          type: 'expense',
          amount: 250,
          date: now,
          status: 'pending',
          createdAt: now,
          updatedAt: now,
        ),
      );
      var acct = await db.query(
        DatabaseTables.accounts,
        where: 'id = ?',
        whereArgs: ['a1_inr'],
      );
      expect((acct.single['current_balance'] as num).toDouble(), 1000.0);

      // Promote to completed -> balance updates by -250
      await repo.updateTransaction(
        TransactionModel(
          id: 'tx_pending',
          sourceAccountId: 'a1_inr',
          type: 'expense',
          amount: 250,
          date: now,
          status: 'completed',
          createdAt: now,
          updatedAt: now,
        ),
      );
      acct = await db.query(
        DatabaseTables.accounts,
        where: 'id = ?',
        whereArgs: ['a1_inr'],
      );
      expect((acct.single['current_balance'] as num).toDouble(), 750.0);

      // User u2 sees no transactions from u1
      final u2List = await repo.getTransactions(userId: 'u2');
      expect(u2List, isEmpty);
    } finally {
      await appDb.close();
    }
  });
}
