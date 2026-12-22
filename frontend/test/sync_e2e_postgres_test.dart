import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_migrations.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/core/sync/backend_session_storage.dart';
import 'package:personal_finance/core/sync/backend_sync_client.dart';
import 'package:personal_finance/core/sync/sync_coordinator.dart';
import 'package:personal_finance/features/accounts/data/models/account.dart';
import 'package:personal_finance/features/accounts/data/repositories/account_repository.dart';
import 'package:personal_finance/features/categories/data/models/category.dart';
import 'package:personal_finance/features/categories/data/repositories/category_repository.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';
import 'package:personal_finance/features/transactions/data/repositories/transaction_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

Future<Database> _openPersistentDeviceDb(String dbPath) async {
  return databaseFactoryFfi.openDatabase(
    dbPath,
    options: OpenDatabaseOptions(
      version: DatabaseMigrations.currentVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        for (final stmt in DatabaseTables.createTableStatements) {
          await db.execute(stmt);
        }
        await DatabaseMigrations.applyV10(db);
        await DatabaseMigrations.applyV11(db);
        await DatabaseMigrations.applyV12(db);
        await DatabaseMigrations.applyV13(db);
        await db.insert('users', {
          'id': 'usr_demo_primary',
          'email': 'local@example.test',
          'username': 'local_user',
          'full_name': 'Local User',
          'password_hash': 'hash',
          'salt': 'salt',
          'created_at': '2026-12-10T00:00:00Z',
          'updated_at': '2026-12-10T00:00:00Z',
        });
      },
    ),
  );
}

Future<dynamic> _apiGet(Uri baseUri, String path, String accessToken) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(baseUri.resolve(path));
    req.headers.set('Authorization', 'Bearer $accessToken');
    req.headers.set('Accept', 'application/json');
    final res = await req.close();
    final text = await utf8.decoder.bind(res).join();
    expect(res.statusCode, 200, reason: 'GET $path failed: $text');
    return (jsonDecode(text) as Map<String, dynamic>)['data'];
  } finally {
    client.close(force: true);
  }
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const baseUrlEnv = String.fromEnvironment('SYNC_E2E_BASE_URL');

  test(
    'full 12-step offline -> restart -> PostgreSQL sync -> multi-device -> conflict -> tombstone E2E',
    () async {
      final baseUri = Uri.parse(baseUrlEnv);
      final tempDir = Directory.systemTemp.createTempSync('pf_e2e_sync_');
      const uuid = Uuid();
      final email = 'e2e.${uuid.v4().substring(0, 8)}@example.test';
      const password = 'E2eStrongPassword#2026';
      final dev1Id = 'dev1-${uuid.v4()}';
      final dev2Id = 'dev2-${uuid.v4()}';
      final db1Path = p.join(tempDir.path, 'device1.db');
      final db2Path = p.join(tempDir.path, 'device2.db');

      final storage1 = InMemoryBackendSessionStorage();
      final storage2 = InMemoryBackendSessionStorage();

      try {
        // Steps 1-2: Open Device 1 offline, register backend link metadata locally or link after restart.
        // Here Device 1 already has a local account-link & device identity before going offline,
        // creates category + account + income + expense completely offline without touching HTTP.
        var db1 = await _openPersistentDeviceDb(db1Path);
        await db1.insert('devices', {
          'id': dev1Id,
          'owner_id': 'usr_demo_primary',
          'platform': 'windows',
          'created_at': '2026-12-10T00:00:00Z',
        });
        await db1.insert('sync_account_links', {
          'local_owner_id': 'usr_demo_primary',
          'remote_owner_id': 'pending_registration',
          'device_id': dev1Id,
          'linked_at': '2026-12-10T00:00:00Z',
          'updated_at': '2026-12-10T00:00:00Z',
        });

        var db1Wrapper = AppDatabase.custom(db1);
        final catRepo1 = CategoryRepository(db1Wrapper);
        final accRepo1 = AccountRepository(db1Wrapper);
        final txRepo1 = TransactionRepository(db1Wrapper);

        final categoryId = uuid.v4();
        final accountId = uuid.v4();
        final incomeId = uuid.v4();
        final expenseId = uuid.v4();

        await catRepo1.createCategory(
          Category(
            id: categoryId,
            name: 'Salary & Household ${uuid.v4().substring(0, 6)}',
            type: 'expense',
            icon: 'shopping_cart',
            color: '0xFF10B981',
          ),
          ownerId: 'usr_demo_primary',
        );
        await accRepo1.createAccount(
          Account(
            id: accountId,
            userId: 'usr_demo_primary',
            name: 'Offline Checking',
            type: 'Bank Account',
            openingBalance: 1000.00,
            currentBalance: 1000.00,
            currency: 'INR',
          ),
        );
        await txRepo1.createTransaction(
          TransactionModel(
            id: incomeId,
            sourceAccountId: accountId,
            type: 'income',
            amount: 500.50,
            date: DateTime(2026, 12, 10),
            createdAt: DateTime(2026, 12, 10),
            updatedAt: DateTime(2026, 12, 10),
            description: 'Offline Bonus',
          ),
        );
        await txRepo1.createTransaction(
          TransactionModel(
            id: expenseId,
            sourceAccountId: accountId,
            categoryId: categoryId,
            type: 'expense',
            amount: 200.25,
            date: DateTime(2026, 12, 11),
            createdAt: DateTime(2026, 12, 11),
            updatedAt: DateTime(2026, 12, 11),
            description: 'Offline Groceries',
          ),
        );

        expect((await accRepo1.getAccountById(accountId))?.currentBalance, 1300.25);

        // Step 3: Close & restart application (close SQLite DB handle and reopen from disk)
        await db1.close();
        db1 = await _openPersistentDeviceDb(db1Path);
        db1Wrapper = AppDatabase.custom(db1);

        // Step 4: Confirm pending changes and local balance remain intact after restart
        final persistedOutbox = await db1.query(
          'sync_outbox',
          where: "status IN ('pending', 'retry')",
          orderBy: 'created_at ASC, rowid ASC',
        );
        expect(persistedOutbox, hasLength(4));
        expect(
          (await AccountRepository(db1Wrapper).getAccountById(accountId))?.currentBalance,
          1300.25,
        );

        // Step 5-6: Restore connectivity, register backend account for Device 1, and synchronize with PostgreSQL
        final session1 = await BackendSyncClient.register(
          baseUri: baseUri,
          localOwnerId: 'usr_demo_primary',
          email: email,
          password: password,
          fullName: 'E2E User',
          deviceId: dev1Id,
          platform: 'windows',
          displayName: 'Device 1',
        );
        await storage1.writeSession(session1);
        await db1.update(
          'sync_account_links',
          {'remote_owner_id': session1.remoteOwnerId},
          where: 'local_owner_id = ?',
          whereArgs: ['usr_demo_primary'],
        );

        final client1 = BackendSyncClient.forSession(
          initialSession: session1,
          sessionStorage: storage1,
        );
        final coord1 = SyncCoordinator(database: db1, client: client1);
        final res1 = await coord1.synchronize('usr_demo_primary');
        expect(res1.pushedCount, 4);
        expect(res1.conflictCount, 0);

        // Step 7: Confirm records exist once on PostgreSQL backend via live REST API
        final serverAccounts = await _apiGet(baseUri, '/api/v1/accounts', session1.accessToken) as List;
        expect(serverAccounts, hasLength(1));
        expect(serverAccounts.single['id'], accountId);
        expect(serverAccounts.single['currentBalanceMinor'], 130025);

        final serverTxs = await _apiGet(baseUri, '/api/v1/transactions', session1.accessToken) as List;
        expect(serverTxs, hasLength(2));

        // Step 8: Log in from a second device belonging to the same user
        final db2 = await _openPersistentDeviceDb(db2Path);
        final session2 = await BackendSyncClient.login(
          baseUri: baseUri,
          localOwnerId: 'usr_demo_primary',
          email: email,
          password: password,
          deviceId: dev2Id,
          platform: 'windows',
          displayName: 'Device 2',
        );
        await storage2.writeSession(session2);
        await db2.insert('devices', {
          'id': dev2Id,
          'owner_id': 'usr_demo_primary',
          'platform': 'windows',
          'created_at': '2026-12-10T00:00:00Z',
        });
        await db2.insert('sync_account_links', {
          'local_owner_id': 'usr_demo_primary',
          'remote_owner_id': session2.remoteOwnerId,
          'device_id': dev2Id,
          'linked_at': '2026-12-10T00:00:00Z',
          'updated_at': '2026-12-10T00:00:00Z',
        });

        final db2Wrapper = AppDatabase.custom(db2);
        final client2 = BackendSyncClient.forSession(
          initialSession: session2,
          sessionStorage: storage2,
        );
        final coord2 = SyncCoordinator(database: db2, client: client2);

        // Step 9: Pull on Device 2 and verify equivalent categories, accounts & exact balances
        final pullRes2 = await coord2.synchronize('usr_demo_primary');
        expect(pullRes2.pulledCount, 4);
        final accRepo2 = AccountRepository(db2Wrapper);
        final txRepo2 = TransactionRepository(db2Wrapper);
        final dev2Accounts = await accRepo2.getAllAccounts(userId: 'usr_demo_primary');
        expect(dev2Accounts, hasLength(1));
        expect(dev2Accounts.single.id, accountId);
        expect(dev2Accounts.single.currentBalance, 1300.25);
        expect((await txRepo2.getTransactions(userId: 'usr_demo_primary')), hasLength(2));

        // Step 10: Modify expense transaction on BOTH devices & verify explicit conflict resolution
        final tx1 = (await TransactionRepository(db1Wrapper).getTransactionById(expenseId))!;
        final tx2 = (await txRepo2.getTransactionById(expenseId))!;

        await TransactionRepository(db1Wrapper).updateTransaction(
          tx1.copyWith(amount: 210.00, description: 'Dev1 Edited Amount'),
        );
        await txRepo2.updateTransaction(
          tx2.copyWith(amount: 260.00, description: 'Dev2 Edited Amount'),
        );

        // Device 1 pushes first (wins server revision)
        await coord1.synchronize('usr_demo_primary');
        // Device 2 pushes -> detects conflict against Device 1's edit -> preserves Dev2's local edit until user resolves!
        final conflictSync = await coord2.synchronize('usr_demo_primary');
        expect(conflictSync.conflictCount, 1);
        final openConflicts = await db2.query('sync_conflicts', where: "status = 'open'");
        expect(openConflicts, hasLength(1));
        expect((await accRepo2.getAccountById(accountId))?.currentBalance, 1240.50); // still Dev2's local 1000 + 500.50 - 260

        // User chooses Keep Server (Dev1's 210.00) -> Device 2 updates & matches exact balance 1290.50!
        await coord2.resolveConflict(
          conflictId: openConflicts.single['id'] as String,
          choice: ConflictResolutionChoice.keepRemote,
        );
        expect((await accRepo2.getAccountById(accountId))?.currentBalance, 1290.50);

        // Step 11: Delete income transaction on Device 1, push, pull tombstone on Device 2 & verify balance reversal
        await TransactionRepository(db1Wrapper).deleteTransaction(incomeId);
        await coord1.synchronize('usr_demo_primary');
        await coord2.synchronize('usr_demo_primary');

        // Expected balance after deleting +500.50 income: 1000 - 210 = 790.00 on PostgreSQL, Dev1, Dev2!
        expect((await AccountRepository(db1Wrapper).getAccountById(accountId))?.currentBalance, 790.00);
        expect((await accRepo2.getAccountById(accountId))?.currentBalance, 790.00);
        final serverAfterDelete = await _apiGet(baseUri, '/api/v1/accounts', session1.accessToken) as List;
        expect(serverAfterDelete.single['currentBalanceMinor'], 79000);

        // Step 12: Repeat sync on both devices and verify zero duplicate writes or balance drift
        await coord1.synchronize('usr_demo_primary');
        await coord2.synchronize('usr_demo_primary');
        expect((await AccountRepository(db1Wrapper).getAccountById(accountId))?.currentBalance, 790.00);
        expect((await accRepo2.getAccountById(accountId))?.currentBalance, 790.00);
        final finalServerTxs = await _apiGet(baseUri, '/api/v1/transactions', session1.accessToken) as List;
        expect(finalServerTxs, hasLength(1));

        await db1.close();
        await db2.close();
      } finally {
        await tempDir.delete(recursive: true);
      }
    },
    skip: baseUrlEnv.isEmpty ? 'Set SYNC_E2E_BASE_URL to run live PostgreSQL E2E test' : false,
  );
}
