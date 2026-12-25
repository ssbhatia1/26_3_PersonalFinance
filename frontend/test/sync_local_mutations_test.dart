import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/features/accounts/data/models/account.dart';
import 'package:personal_finance/features/accounts/data/models/account_validation.dart';
import 'package:personal_finance/features/accounts/data/repositories/account_repository.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';
import 'package:personal_finance/features/transactions/data/repositories/transaction_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase databaseManager;

  setUp(() async {
    databaseManager = AppDatabase.inMemory();
    final db = await databaseManager.database;
    await db.insert('devices', {
      'id': 'device_local_mutation_test',
      'owner_id': 'usr_demo_primary',
      'platform': 'windows',
      'created_at': '2026-12-10T00:00:00Z',
    });
    await db.insert('sync_account_links', {
      'local_owner_id': 'usr_demo_primary',
      'remote_owner_id': 'remote_user_test',
      'device_id': 'device_local_mutation_test',
      'linked_at': '2026-12-10T00:00:00Z',
      'updated_at': '2026-12-10T00:00:00Z',
    });
  });

  tearDown(() async {
    await databaseManager.close();
  });

  test(
    'account and transaction writes enqueue safe owner-linked snapshots',
    () async {
      final accountRepository = AccountRepository(databaseManager);
      final transactionRepository = TransactionRepository(databaseManager);
      const account = Account(
        id: 'account_local_sync_test',
        userId: 'usr_demo_primary',
        accountToken: 'secret-account-token',
        name: 'Local checking',
        type: 'Bank Account',
        openingBalance: 125.25,
        currentBalance: 125.25,
        currency: 'INR',
      );

      await accountRepository.createAccount(account);
      await transactionRepository.createTransaction(
        TransactionModel(
          id: 'transaction_local_sync_test',
          sourceAccountId: account.id,
          type: 'expense',
          amount: 25.75,
          date: DateTime(2026, 12, 10),
          createdAt: DateTime(2026, 12, 10),
          updatedAt: DateTime(2026, 12, 10),
        ),
      );

      final db = await databaseManager.database;
      final mutations = await db.query(
        'sync_outbox',
        columns: ['entity_type', 'entity_id', 'payload_json'],
        orderBy: 'created_at, rowid',
      );
      expect(mutations, hasLength(2));

      final accountPayload =
          jsonDecode(mutations[0]['payload_json'] as String) as Map;
      expect(accountPayload['openingBalanceDecimal'], '125.25');
      expect(accountPayload, isNot(contains('account_token')));
      expect(accountPayload, isNot(contains('secret-account-token')));

      final transactionPayload =
          jsonDecode(mutations[1]['payload_json'] as String) as Map;
      expect(transactionPayload['amountDecimal'], '25.75');
      expect(transactionPayload['currencyCode'], 'INR');
      expect(transactionPayload['localDate'], '2026-12-10');
      expect(transactionPayload, isNot(contains('occurredAtUtc')));
    },
  );

  test(
    'local writes remain available without an explicit backend link',
    () async {
      final db = await databaseManager.database;
      await db.delete('sync_account_links');

      const account = Account(
        id: 'account_unlinked_test',
        userId: 'usr_demo_primary',
        name: 'Offline account',
        type: 'Cash',
        openingBalance: 10,
        currentBalance: 10,
      );
      final accountRepository = AccountRepository(databaseManager);
      await accountRepository.createAccount(account);

      expect(await db.query('accounts'), isNotEmpty);
      expect(await db.query('sync_outbox'), isEmpty);

      await db.insert('sync_account_links', {
        'local_owner_id': 'usr_demo_primary',
        'remote_owner_id': 'remote_user_test',
        'device_id': 'device_local_mutation_test',
        'linked_at': '2026-12-10T00:00:00Z',
        'updated_at': '2026-12-10T00:00:00Z',
      });
      await accountRepository.updateAccount(account);

      final mutation = (await db.query('sync_outbox')).single;
      expect(mutation['entity_type'], 'account');
      expect(mutation['operation'], 'create');
    },
  );

  test(
    'transaction updates and deletes preserve per-entity outbox order',
    () async {
      final accountRepository = AccountRepository(databaseManager);
      final transactionRepository = TransactionRepository(databaseManager);
      const account = Account(
        id: 'account_transaction_order_test',
        userId: 'usr_demo_primary',
        name: 'Local checking',
        type: 'Bank Account',
        openingBalance: 100,
        currentBalance: 100,
      );
      final initial = TransactionModel(
        id: 'transaction_order_test',
        sourceAccountId: account.id,
        type: 'expense',
        amount: 10,
        date: DateTime(2026, 12, 10),
        createdAt: DateTime(2026, 12, 10),
        updatedAt: DateTime(2026, 12, 10),
      );

      await accountRepository.createAccount(account);
      await transactionRepository.createTransaction(initial);
      await transactionRepository.updateTransaction(
        initial.copyWith(amount: 12, updatedAt: DateTime(2026, 12, 11)),
      );
      await transactionRepository.deleteTransaction(initial.id);

      final db = await databaseManager.database;
      final transactionMutations = await db.query(
        'sync_outbox',
        columns: ['operation', 'base_revision'],
        where: 'entity_type = ? AND entity_id = ?',
        whereArgs: ['transaction', initial.id],
        orderBy: 'rowid',
      );
      expect(transactionMutations.map((row) => row['operation']), [
        'create',
        'update',
        'delete',
      ]);
      expect(transactionMutations.map((row) => row['base_revision']), [
        0,
        1,
        2,
      ]);
    },
  );

  test(
    'account deletion protects referenced accounts, archive queues update, and unreferenced deletion queues tombstone',
    () async {
      final accountRepository = AccountRepository(databaseManager);
      final transactionRepository = TransactionRepository(databaseManager);
      const account = Account(
        id: 'account_delete_sync_test',
        userId: 'usr_demo_primary',
        name: 'Local checking',
        type: 'Bank Account',
        openingBalance: 100,
        currentBalance: 100,
      );
      final tx = TransactionModel(
        id: 'transaction_delete_sync_test',
        sourceAccountId: account.id,
        type: 'expense',
        amount: 10,
        date: DateTime(2026, 12, 10),
        createdAt: DateTime(2026, 12, 10),
        updatedAt: DateTime(2026, 12, 10),
      );

      await accountRepository.createAccount(account);
      await transactionRepository.createTransaction(tx);

      await expectLater(
        () => accountRepository.deleteAccount(account.id),
        throwsA(isA<AccountHasHistoryException>()),
      );

      final db = await databaseManager.database;
      final mutationsBeforeTxDelete = await db.query(
        'sync_outbox',
        columns: ['entity_type', 'entity_id', 'operation'],
        orderBy: 'rowid',
      );
      expect(mutationsBeforeTxDelete.map((row) => row['operation']), [
        'create',
        'create',
      ]);

      await accountRepository.archiveAccount(account.id);
      await transactionRepository.deleteTransaction(tx.id);
      await accountRepository.deleteAccount(account.id);

      final mutations = await db.query(
        'sync_outbox',
        columns: ['entity_type', 'entity_id', 'operation'],
        orderBy: 'rowid',
      );
      expect(mutations.map((row) => row['operation']), [
        'create',
        'create',
        'update',
        'delete',
        'delete',
      ]);
      expect(mutations.map((row) => row['entity_id']), [
        account.id,
        tx.id,
        account.id,
        tx.id,
        account.id,
      ]);
      expect(
        (await db.query(
          'transactions',
          columns: ['is_deleted'],
          where: 'id = ?',
          whereArgs: [tx.id],
        )).single['is_deleted'],
        1,
      );
      expect(
        (await db.query(
          'accounts',
          columns: ['is_deleted'],
          where: 'id = ?',
          whereArgs: [account.id],
        )).single['is_deleted'],
        1,
      );
    },
  );
}
