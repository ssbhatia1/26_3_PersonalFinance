import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_migrations.dart';
import 'package:personal_finance/core/database/database_tables.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('fresh v21 database exposes canonical minor-unit columns', () async {
    final appDb = AppDatabase.inMemory();
    try {
      final db = await appDb.database;
      expect(await db.getVersion(), DatabaseMigrations.currentVersion);

      final accountColumns = await db.rawQuery('PRAGMA table_info(accounts)');
      expect(
        accountColumns.any((row) => row['name'] == 'opening_balance_minor'),
        isTrue,
      );
      expect(
        accountColumns.any((row) => row['name'] == 'current_balance_minor'),
        isTrue,
      );

      final transactionColumns = await db.rawQuery(
        'PRAGMA table_info(transactions)',
      );
      expect(
        transactionColumns.any((row) => row['name'] == 'amount_minor'),
        isTrue,
      );

      final migration = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'canonical_money_migration'",
      );
      expect(migration, hasLength(1));
    } finally {
      await appDb.close();
    }
  });

  test(
    'v21 migration backfills 0, 2, and 3 decimal currencies exactly',
    () async {
      final appDb = AppDatabase.inMemory();
      try {
        final db = await appDb.database;
        const now = '2026-12-29T00:00:00.000Z';

        await db.insert(DatabaseTables.users, {
          'id': 'u1',
          'username': 'u1',
          'full_name': 'Owner',
          'email': 'u1@example.com',
          'password_hash': 'hash',
          'salt': 'salt',
          'created_at': now,
          'updated_at': now,
        });

        await db.insert(DatabaseTables.accounts, {
          'id': 'a_jpy',
          'user_id': 'u1',
          'name': 'JPY',
          'type': 'cash',
          'opening_balance': 123.0,
          'current_balance': 150.0,
          'currency': 'JPY',
          'status': 'active',
        });
        await db.insert(DatabaseTables.accounts, {
          'id': 'a_usd',
          'user_id': 'u1',
          'name': 'USD',
          'type': 'bank',
          'opening_balance': 10.12,
          'current_balance': 11.25,
          'currency': 'USD',
          'status': 'active',
        });
        await db.insert(DatabaseTables.accounts, {
          'id': 'a_bhd',
          'user_id': 'u1',
          'name': 'BHD',
          'type': 'bank',
          'opening_balance': 1.234,
          'current_balance': 2.345,
          'currency': 'BHD',
          'status': 'active',
        });

        await db.insert(DatabaseTables.transactions, {
          'id': 'tx_jpy',
          'source_account_id': 'a_jpy',
          'type': 'expense',
          'amount': 123.0,
          'date': now,
          'status': 'completed',
          'created_at': now,
          'updated_at': now,
        });
        await db.insert(DatabaseTables.transactions, {
          'id': 'tx_bhd',
          'source_account_id': 'a_bhd',
          'type': 'expense',
          'amount': 1.234,
          'date': now,
          'status': 'completed',
          'created_at': now,
          'updated_at': now,
        });

        await DatabaseMigrations.applyV21(db);

        final accounts = await db.query(
          DatabaseTables.accounts,
          where: 'id IN (?, ?, ?)',
          whereArgs: ['a_jpy', 'a_usd', 'a_bhd'],
          orderBy: 'id',
        );
        final byId = {for (final row in accounts) row['id'] as String: row};

        expect(byId['a_jpy']!['opening_balance_minor'], 123);
        expect(byId['a_jpy']!['current_balance_minor'], 150);
        expect(byId['a_usd']!['opening_balance_minor'], 1012);
        expect(byId['a_usd']!['current_balance_minor'], 1125);
        expect(byId['a_bhd']!['opening_balance_minor'], 1234);
        expect(byId['a_bhd']!['current_balance_minor'], 2345);

        final transactions = await db.query(
          DatabaseTables.transactions,
          where: 'id IN (?, ?)',
          whereArgs: ['tx_jpy', 'tx_bhd'],
          orderBy: 'id',
        );
        final txById = {
          for (final row in transactions) row['id'] as String: row,
        };
        expect(txById['tx_jpy']!['amount_minor'], 123);
        expect(txById['tx_bhd']!['amount_minor'], 1234);

        final audit = await db.query(
          'canonical_money_migration',
          where: 'table_name = ?',
          whereArgs: ['accounts'],
          limit: 1,
        );
        expect(audit, hasLength(1));
        expect(audit.first['status'], 'complete');
      } finally {
        await appDb.close();
      }
    },
  );
}
