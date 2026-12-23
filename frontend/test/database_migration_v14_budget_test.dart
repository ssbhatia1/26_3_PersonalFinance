import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_migrations.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/budgets/data/models/budget.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDirectory;
  late String legacyDbPath;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tempDirectory = Directory.systemTemp.createTempSync('personal_finance_v13_');
    legacyDbPath = '${tempDirectory.path}${Platform.pathSeparator}legacy-v13.db';
    final db = await databaseFactory.openDatabase(
      legacyDbPath,
      options: OpenDatabaseOptions(
        version: 13,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: _createVersion13BudgetFixture,
      ),
    );
    await db.close();
  });

  tearDown(() async {
    await tempDirectory.delete(recursive: true);
  });

  test('v14 preserves v13 budget rows and leaves legacy sync fields unresolved', () async {
    final version13 = await databaseFactory.openDatabase(
      legacyDbPath,
      options: OpenDatabaseOptions(version: 13),
    );
    final before = await _legacyBudgetRows(version13);
    await version13.close();

    final manager = AppDatabase.atPath(legacyDbPath);
    try {
      final db = await manager.database;
      final rows = await db.query('budgets', orderBy: 'id');
      expect(rows, hasLength(6));
      expect(await _legacyBudgetRows(db), before);
      expect(rows.map((row) => row['id']).toList(), [
        'budget-account',
        'budget-category',
        'budget-deleted',
        'budget-fractional',
        'budget-overall',
        'budget-recurring',
      ]);

      final category = rows.singleWhere((row) => row['id'] == 'budget-category');
      expect(category['name'], 'Legacy category budget');
      expect(category['scope'], 'category');
      expect(category['period_type'], 'monthly');
      expect(category['category_id'], 'legacy-category');
      expect(category['amount_limit'], 1234.5);
      expect(category['start_date'], '2026-01-01');
      expect(category['end_date'], '2026-01-31');
      expect(category['is_recurring'], 0);
      expect(category['is_deleted'], 0);

      final overall = rows.singleWhere((row) => row['id'] == 'budget-overall');
      expect(overall['scope'], 'overall');
      expect(overall['category_id'], isNull);

      final accountScoped = rows.singleWhere((row) => row['id'] == 'budget-account');
      expect(accountScoped['scope'], 'account');
      expect(accountScoped['account_id'], isNull);

      final deleted = rows.singleWhere((row) => row['id'] == 'budget-deleted');
      expect(deleted['is_deleted'], 1);
      final recurring = rows.singleWhere((row) => row['id'] == 'budget-recurring');
      expect(recurring['is_recurring'], 1);
      final fractional = rows.singleWhere((row) => row['id'] == 'budget-fractional');
      expect(fractional['amount_limit'], 19.995);

      for (final row in rows) {
        expect(row['owner_id'], isNull);
        expect(row['account_id'], isNull);
        expect(row['currency_code'], isNull);
        expect(row['amount_limit_minor'], isNull);
        expect(row['sync_status'], 'legacy_unresolved');
      }
      expect(
        (await db.rawQuery('PRAGMA user_version')).single['user_version'],
        DatabaseMigrations.currentVersion,
      );
    } finally {
      await manager.close();
    }
  });

  test('v14 migration is repeatable and does not alter unresolved records', () async {
    final db = await databaseFactory.openDatabase(
      legacyDbPath,
      options: OpenDatabaseOptions(
        version: 13,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON');
        },
      ),
    );
    try {
      await DatabaseMigrations.applyV14(db);
      final before = await db.query('budgets', orderBy: 'id');
      await DatabaseMigrations.applyV14(db);
      expect(await db.query('budgets', orderBy: 'id'), before);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      await db.close();
    }
  });

  test('fresh databases create v14 budget columns with local-only defaults', () async {
    final manager = AppDatabase.inMemory();
    try {
      final db = await manager.database;
      final columns = await db.rawQuery('PRAGMA table_info(budgets)');
      final names = columns.map((column) => column['name']).toSet();
      expect(
        names,
        containsAll({
          'owner_id',
          'account_id',
          'currency_code',
          'amount_limit_minor',
          'sync_status',
        }),
      );

      await db.insert('budgets', {
        'id': 'fresh-local-budget',
        'scope': 'overall',
        'period_type': 'monthly',
        'amount_limit': 50.25,
        'start_date': '2026-01-01',
        'end_date': '2026-01-31',
      });
      final row = (await db.query('budgets')).single;
      expect(row['owner_id'], isNull);
      expect(row['currency_code'], isNull);
      expect(row['amount_limit_minor'], isNull);
      expect(row['sync_status'], 'local_only');
    } finally {
      await manager.close();
    }
  });
}

Future<void> _createVersion13BudgetFixture(Database db, int version) async {
  for (final statement in DatabaseTables.createTableStatements) {
    if (statement.trimLeft().startsWith('CREATE TABLE IF NOT EXISTS budgets')) {
      continue;
    }
    await db.execute(statement);
  }
  await DatabaseMigrations.applyV10(db);
  await DatabaseMigrations.applyV11(db);
  await DatabaseMigrations.applyV12(db);
  await DatabaseMigrations.applyV13(db);

  await db.insert('users', {
    'id': 'legacy-budget-owner',
    'email': 'legacy-budget@example.test',
    'username': 'legacy_budget_owner',
    'full_name': 'Legacy Budget Owner',
    'password_hash': 'hash',
    'salt': 'salt',
    'created_at': '2026-01-01T00:00:00Z',
    'updated_at': '2026-01-01T00:00:00Z',
  });
  await db.execute('''
    CREATE TABLE budgets (
      id TEXT PRIMARY KEY,
      name TEXT,
      category_id TEXT,
      scope TEXT NOT NULL DEFAULT 'category',
      period_type TEXT NOT NULL DEFAULT 'monthly',
      amount_limit REAL NOT NULL,
      start_date TEXT NOT NULL,
      end_date TEXT NOT NULL,
      is_recurring INTEGER NOT NULL DEFAULT 0,
      is_deleted INTEGER NOT NULL DEFAULT 0,
      FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE CASCADE
    )
  ''');
  await db.insert('categories', {
    'id': 'legacy-category',
    'name': 'Legacy category',
    'type': 'expense',
    'icon': 'tag',
    'color': 'blue',
  });

  final fixtures = [
    _legacyBudget('budget-category', name: 'Legacy category budget', categoryId: 'legacy-category', amount: 1234.5),
    _legacyBudget('budget-overall', name: 'Legacy overall budget', scope: 'overall', amount: 500),
    _legacyBudget('budget-account', name: 'Legacy account budget', scope: 'account', amount: 250),
    _legacyBudget('budget-deleted', name: 'Deleted budget', amount: 80, deleted: true),
    _legacyBudget('budget-recurring', name: 'Recurring budget', amount: 900, recurring: true),
    _legacyBudget('budget-fractional', name: 'Fractional budget', amount: 19.995),
  ];
  for (final fixture in fixtures) {
    await db.insert('budgets', fixture);
  }
}

Future<List<Map<String, Object?>>> _legacyBudgetRows(DatabaseExecutor db) async {
  return db.query(
    'budgets',
    columns: [
      'id',
      'name',
      'category_id',
      'scope',
      'period_type',
      'amount_limit',
      'start_date',
      'end_date',
      'is_recurring',
      'is_deleted',
    ],
    orderBy: 'id',
  );
}

Map<String, Object?> _legacyBudget(
  String id, {
  required String name,
  String scope = 'category',
  String? categoryId,
  required double amount,
  bool recurring = false,
  bool deleted = false,
}) => {
  'id': id,
  'name': name,
  'category_id': categoryId,
  'scope': scope,
  'period_type': 'monthly',
  'amount_limit': amount,
  'start_date': '2026-01-01',
  'end_date': '2026-01-31',
  'is_recurring': recurring ? 1 : 0,
  'is_deleted': deleted ? 1 : 0,
};
