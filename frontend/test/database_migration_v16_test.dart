import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_migrations.dart';
import 'package:personal_finance/core/database/database_tables.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('fresh v16 database creates all paid-module tables with clean FK check', () async {
    final appDb = AppDatabase.inMemory();
    try {
      final db = await appDb.database;
      expect(await db.getVersion(), DatabaseMigrations.currentVersion);

      const expectedTables = [
        DatabaseTables.taxCategoryTags,
        DatabaseTables.households,
        DatabaseTables.householdMembers,
        DatabaseTables.householdAccountShares,
        DatabaseTables.automationRules,
        DatabaseTables.automationRuleExecutions,
        DatabaseTables.localNotifications,
        DatabaseTables.supportRequests,
      ];

      final rows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      );
      final existing = rows.map((r) => r['name'] as String).toSet();
      for (final table in expectedTables) {
        expect(existing, contains(table), reason: 'Missing table $table');
      }

      final fkErrors = await db.rawQuery('PRAGMA foreign_key_check');
      expect(fkErrors, isEmpty);
    } finally {
      await appDb.close();
    }
  });

  test('applyV16 upgrades a v15 database idempotently without losing existing rows', () async {
    final tempDir = await Directory.systemTemp.createTemp('pf_v16_mig_');
    final dbPath = p.join(tempDir.path, 'legacy_v15.db');
    try {
      final db = await databaseFactory.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 15,
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE users (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                email TEXT NOT NULL UNIQUE,
                password_hash TEXT NOT NULL,
                created_at TEXT NOT NULL
              );
            ''');
            await db.execute('''
              CREATE TABLE categories (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                type TEXT NOT NULL
              );
            ''');
            await db.execute('''
              CREATE TABLE accounts (
                id TEXT PRIMARY KEY,
                user_id TEXT,
                name TEXT NOT NULL
              );
            ''');
            await db.insert('users', {
              'id': 'u1',
              'name': 'Existing User',
              'email': 'u1@example.com',
              'password_hash': 'hash',
              'created_at': '2026-01-01T00:00:00Z',
            });
            await db.insert('categories', {
              'id': 'c1',
              'name': 'Salary',
              'type': 'income',
            });
            await db.insert('accounts', {
              'id': 'a1',
              'user_id': 'u1',
              'name': 'Primary Bank',
            });
          },
        ),
      );

      await DatabaseMigrations.applyV16(db);
      // Verify idempotency
      await DatabaseMigrations.applyV16(db);
      await db.setVersion(16);

      final users = await db.query('users');
      final accounts = await db.query('accounts');
      final categories = await db.query('categories');
      expect(users, hasLength(1));
      expect(accounts, hasLength(1));
      expect(categories, hasLength(1));

      final fkErrors = await db.rawQuery('PRAGMA foreign_key_check');
      expect(fkErrors, isEmpty);
      await db.close();
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  });
}
