import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_migrations.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('v22 creates statement staging and reconciliation tables', () async {
    final appDb = AppDatabase.inMemory();
    try {
      final db = await appDb.database;
      expect(await db.getVersion(), DatabaseMigrations.currentVersion);

      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name IN ('statement_import_batches', 'statement_import_staging')",
      );
      expect(tables.map((row) => row['name']).toSet(), {
        'statement_import_batches',
        'statement_import_staging',
      });

      final fkErrors = await db.rawQuery('PRAGMA foreign_key_check');
      expect(fkErrors, isEmpty);
    } finally {
      await appDb.close();
    }
  });
}
