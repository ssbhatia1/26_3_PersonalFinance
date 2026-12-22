import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_migrations.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDirectory;
  late String legacyDbPath;
  late Database legacyDb;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tempDirectory = Directory.systemTemp.createTempSync('personal_finance_v9_');
    legacyDbPath = '${tempDirectory.path}${Platform.pathSeparator}legacy-v9.db';
    legacyDb = await openDatabase(
      legacyDbPath,
      options: OpenDatabaseOptions(
        version: 9,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          for (final statement in DatabaseTables.createTableStatements) {
            await db.execute(statement);
          }
        },
      ),
    );

    await _insertRepresentativeV9Data(legacyDb);
  });

  tearDown(() async {
    await legacyDb.close();
    await tempDirectory.delete(recursive: true);
  });

  test(
    'v11 adds base revisions and owner-scoped account links repeatably',
    () async {
      await DatabaseMigrations.applyV10(legacyDb);
      await DatabaseMigrations.applyV11(legacyDb);
      await DatabaseMigrations.applyV11(legacyDb);

      final columns = await legacyDb.rawQuery('PRAGMA table_info(sync_outbox)');
      expect(
        columns.any((column) => column['name'] == 'base_revision'),
        isTrue,
      );

      await legacyDb.insert('devices', {
        'id': 'device_link_test',
        'owner_id': 'user_legacy_test',
        'platform': 'windows',
        'created_at': '2026-01-01T00:00:00Z',
      });
      await legacyDb.insert('sync_account_links', {
        'local_owner_id': 'user_legacy_test',
        'remote_owner_id': 'remote_user_test',
        'device_id': 'device_link_test',
        'linked_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      });

      final link = await legacyDb.query('sync_account_links');
      expect(link.single['last_pulled_revision'], 0);
    },
  );

  test(
    'v10 migration preserves all representative v9 rows and identifiers',
    () async {
      final before = await _snapshotLegacyRows(legacyDb);

      await DatabaseMigrations.applyV10(legacyDb);

      final after = await _snapshotLegacyRows(legacyDb);
      expect(after, equals(before));

      final tableNames = (await legacyDb.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      )).map((row) => row['name'] as String).toSet();
      expect(tableNames, containsAll({'devices', 'sync_outbox', 'sync_state'}));
      expect(await legacyDb.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
        (await legacyDb.rawQuery(
          'PRAGMA integrity_check',
        )).single['integrity_check'],
        'ok',
      );
    },
  );

  test(
    'v10 migration is repeatable and enforces owner-scoped idempotency',
    () async {
      await DatabaseMigrations.applyV10(legacyDb);
      await DatabaseMigrations.applyV10(legacyDb);

      await legacyDb.insert('devices', {
        'id': 'device_legacy_test',
        'owner_id': 'user_legacy_test',
        'platform': 'windows',
        'display_name': 'Test desktop',
        'created_at': '2026-01-01T00:00:00Z',
      });

      final mutation = {
        'id': 'mutation_legacy_test',
        'owner_id': 'user_legacy_test',
        'device_id': 'device_legacy_test',
        'entity_type': 'transaction',
        'entity_id': 'tx_legacy_test',
        'operation': 'create',
        'payload_version': 1,
        'payload_json': '{"type":"expense"}',
        'idempotency_key': 'idem_legacy_test',
        'status': 'pending',
        'attempt_count': 0,
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      };
      await legacyDb.insert('sync_outbox', mutation);

      await expectLater(
        legacyDb.insert('sync_outbox', {
          ...mutation,
          'id': 'mutation_duplicate_test',
        }),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        legacyDb.insert('sync_outbox', {
          ...mutation,
          'id': 'mutation_cross_owner_test',
          'owner_id': 'another_user',
          'idempotency_key': 'idem_cross_owner_test',
        }),
        throwsA(isA<DatabaseException>()),
      );
    },
  );

  test(
    'opening a v9 database at the latest version runs migrations and preserves existing data',
    () async {
      final before = await _snapshotLegacyRows(legacyDb);
      await legacyDb.close();

      final upgradedDb = await openDatabase(
        legacyDbPath,
        version: DatabaseMigrations.currentVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 10 && newVersion >= 10) {
            await DatabaseMigrations.applyV10(db);
          }
          if (oldVersion < 11 && newVersion >= 11) {
            await DatabaseMigrations.applyV11(db);
          }
        },
      );
      legacyDb = upgradedDb;

      expect(await _snapshotLegacyRows(upgradedDb), equals(before));
      expect(
        (await upgradedDb.rawQuery(
          'PRAGMA user_version',
        )).single['user_version'],
        DatabaseMigrations.currentVersion,
      );
      expect(await upgradedDb.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test('new databases create sync tables with foreign keys enabled', () async {
    final dbManager = AppDatabase.inMemory();
    try {
      final db = await dbManager.database;
      final tables = (await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      )).map((row) => row['name'] as String).toSet();
      expect(
        tables,
        containsAll({
          'devices',
          'sync_outbox',
          'sync_state',
          'sync_account_links',
        }),
      );
      expect(
        (await db.rawQuery('PRAGMA foreign_keys')).single['foreign_keys'],
        1,
      );
    } finally {
      await dbManager.close();
    }
  });
}

Future<void> _insertRepresentativeV9Data(DatabaseExecutor db) async {
  await db.insert('users', {
    'id': 'user_legacy_test',
    'email': 'legacy@example.test',
    'username': 'legacy_test',
    'full_name': 'Legacy User',
    'password_hash': 'hash',
    'salt': 'salt',
    'created_at': '2026-01-01T00:00:00Z',
    'updated_at': '2026-01-01T00:00:00Z',
  });
  await db.insert('accounts', {
    'id': 'acc_legacy_test',
    'user_id': 'user_legacy_test',
    'account_token': 'tok_legacy_test',
    'name': 'Legacy account',
    'type': 'Bank Account',
    'opening_balance': 100.25,
    'current_balance': 82.75,
    'currency': 'USD',
    'status': 'active',
  });
  await db.insert('categories', {
    'id': 'cat_legacy_test',
    'name': 'Legacy food',
    'type': 'expense',
    'icon': 'food',
    'color': 'green',
  });
  await db.insert('transactions', {
    'id': 'tx_legacy_test',
    'source_account_id': 'acc_legacy_test',
    'type': 'expense',
    'category_id': 'cat_legacy_test',
    'amount': 17.50,
    'date': '2026-01-02T09:00:00Z',
    'status': 'completed',
    'created_at': '2026-01-02T09:00:00Z',
    'updated_at': '2026-01-02T09:00:00Z',
  });
  await db.insert('budgets', {
    'id': 'budget_legacy_test',
    'category_id': 'cat_legacy_test',
    'scope': 'category',
    'period_type': 'monthly',
    'amount_limit': 250.0,
    'start_date': '2026-01-01',
    'end_date': '2026-01-31',
  });
  await db.insert('recurring_transactions', {
    'id': 'schedule_legacy_test',
    'title': 'Legacy schedule',
    'source_account_id': 'acc_legacy_test',
    'type': 'expense',
    'category_id': 'cat_legacy_test',
    'amount': 10.0,
    'frequency': 'monthly',
    'start_date': '2026-01-01',
    'next_execution_date': '2026-02-01',
  });
  await db.insert('payment_records', {
    'id': 'payment_legacy_test',
    'schedule_id': 'schedule_legacy_test',
    'transaction_id': 'tx_legacy_test',
    'title': 'Legacy payment',
    'source_account_id': 'acc_legacy_test',
    'type': 'expense',
    'amount': 10.0,
    'due_date': '2026-02-01',
    'created_at': '2026-01-01T00:00:00Z',
    'updated_at': '2026-01-01T00:00:00Z',
  });
  await db.insert('loans', {
    'id': 'loan_legacy_test',
    'account_id': 'acc_legacy_test',
    'borrower_lender_name': 'Legacy lender',
    'loan_type': 'borrowed',
    'principal': 500.0,
    'outstanding_balance': 400.0,
    'start_date': '2026-01-01',
  });
  await db.insert('loan_repayments', {
    'id': 'repayment_legacy_test',
    'loan_id': 'loan_legacy_test',
    'payment_amount': 100.0,
    'principal_amount': 90.0,
    'interest_amount': 10.0,
    'payment_date': '2026-02-01',
    'account_id': 'acc_legacy_test',
    'created_at': '2026-02-01T00:00:00Z',
  });
  await db.insert('financial_goals', {
    'id': 'goal_legacy_test',
    'name': 'Legacy goal',
    'target_amount': 1000.0,
    'current_amount': 200.0,
    'target_date': '2026-12-31',
    'linked_account_id': 'acc_legacy_test',
  });
  await db.insert('investments', {
    'id': 'investment_legacy_test',
    'name': 'Legacy investment',
    'type': 'Other',
    'account_id': 'acc_legacy_test',
    'invested_amount': 100.0,
    'current_value': 110.0,
    'start_date': '2026-01-01',
    'created_at': '2026-01-01T00:00:00Z',
    'updated_at': '2026-01-01T00:00:00Z',
  });
  await db.insert('attachments', {
    'id': 'attachment_legacy_test',
    'transaction_id': 'tx_legacy_test',
    'account_id': 'acc_legacy_test',
    'file_name': 'receipt.jpg',
    'file_path': 'legacy/receipt.jpg',
    'file_type': 'image/jpeg',
    'uploaded_at': '2026-01-02T09:00:00Z',
  });
  await db.insert('account_adjustments', {
    'id': 'adjustment_legacy_test',
    'account_id': 'acc_legacy_test',
    'previous_balance': 80.0,
    'new_balance': 82.75,
    'adjustment_amount': 2.75,
    'adjustment_type': 'increase',
    'reason': 'Legacy correction',
    'created_at': '2026-01-03T00:00:00Z',
  });
  await db.insert('audit_logs', {
    'id': 'audit_legacy_test',
    'entity_type': 'TRANSACTION',
    'entity_id': 'tx_legacy_test',
    'action': 'CREATE',
    'timestamp': '2026-01-02T09:00:00Z',
  });
  await db.insert('settings', {'key': 'legacy_preference', 'value': 'kept'});
  await db.insert('sensitive_tokens', {
    'token_id': 'token_legacy_test',
    'user_id': 'user_legacy_test',
    'masked_value': '**** 1234',
    'tokenized_surrogate': 'tok_legacy_test',
    'created_at': '2026-01-01T00:00:00Z',
  });
  await db.insert('user_sessions', {
    'token': 'session_legacy_test',
    'user_id': 'user_legacy_test',
    'created_at': '2026-01-01T00:00:00Z',
    'expires_at': '2026-02-01T00:00:00Z',
  });
}

Future<Map<String, List<Map<String, Object?>>>> _snapshotLegacyRows(
  DatabaseExecutor db,
) async {
  const tables = [
    'users',
    'accounts',
    'categories',
    'transactions',
    'budgets',
    'recurring_transactions',
    'payment_records',
    'loans',
    'loan_repayments',
    'financial_goals',
    'investments',
    'attachments',
    'account_adjustments',
    'audit_logs',
    'settings',
    'sensitive_tokens',
    'user_sessions',
  ];
  final snapshot = <String, List<Map<String, Object?>>>{};
  for (final table in tables) {
    snapshot[table] = await db.query(table);
  }
  return snapshot;
}
