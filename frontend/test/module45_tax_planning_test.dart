import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/tax_planning/data/repositories/tax_planning_repository.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<AppDatabase> seedDb() async {
    final appDb = AppDatabase.inMemory();
    final db = await appDb.database;
    final now = '2026-04-01T00:00:00.000Z';

    await db.insert(DatabaseTables.users, {
      'id': 'u1',
      'username': 'u1',
      'full_name': 'Owner One',
      'email': 'u1@example.com',
      'password_hash': 'h1',
      'salt': 's1',
      'created_at': now,
      'updated_at': now,
    });
    await db.insert(DatabaseTables.users, {
      'id': 'u2',
      'username': 'u2',
      'full_name': 'Owner Two',
      'email': 'u2@example.com',
      'password_hash': 'h2',
      'salt': 's2',
      'created_at': now,
      'updated_at': now,
    });

    await db.insert(DatabaseTables.accounts, {
      'id': 'a1',
      'user_id': 'u1',
      'name': 'U1 Bank',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 0,
      'current_balance': 0,
      'status': 'active',
      'is_deleted': 0,
      'account_token': 'tok_u1',
    });
    await db.insert(DatabaseTables.accounts, {
      'id': 'a2',
      'user_id': 'u2',
      'name': 'U2 Bank',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 0,
      'current_balance': 0,
      'status': 'active',
      'is_deleted': 0,
      'account_token': 'tok_u2',
    });

    await db.insert(DatabaseTables.categories, {
      'id': 'cat_sal',
      'name': 'Salary',
      'type': 'income',
      'icon': 'work',
      'color': 0xFF00AA00,
    });
    await db.insert(DatabaseTables.categories, {
      'id': 'cat_80c',
      'name': 'PPF Investment',
      'type': 'expense',
      'icon': 'savings',
      'color': 0xFF0000AA,
    });
    await db.insert(DatabaseTables.categories, {
      'id': 'cat_untagged',
      'name': 'Misc Expense',
      'type': 'expense',
      'icon': 'more',
      'color': 0xFF666666,
    });

    // Inside FY 2025-26 (Apr 1, 2025 - Mar 31, 2026)
    await db.insert(DatabaseTables.transactions, {
      'id': 't1',
      'source_account_id': 'a1',
      'category_id': 'cat_sal',
      'type': 'income',
      'amount': 100000.0,
      'date': '2025-05-10T10:00:00.000',
      'created_at': now,
      'updated_at': now,
      'description': 'May Salary',
      'status': 'completed',
      'is_deleted': 0,
    });
    await db.insert(DatabaseTables.transactions, {
      'id': 't2',
      'source_account_id': 'a1',
      'category_id': 'cat_80c',
      'type': 'expense',
      'amount': 20000.0,
      'date': '2025-08-15T10:00:00.000',
      'created_at': now,
      'updated_at': now,
      'description': 'PPF deposit',
      'status': 'completed',
      'is_deleted': 0,
    });
    await db.insert(DatabaseTables.transactions, {
      'id': 't3',
      'source_account_id': 'a1',
      'category_id': 'cat_untagged',
      'type': 'expense',
      'amount': 5000.0,
      'date': '2026-01-10T10:00:00.000',
      'created_at': now,
      'updated_at': now,
      'description': 'Unclassified item',
      'status': 'completed',
      'is_deleted': 0,
    });
    // Outside FY 2025-26
    await db.insert(DatabaseTables.transactions, {
      'id': 't_out',
      'source_account_id': 'a1',
      'category_id': 'cat_sal',
      'type': 'income',
      'amount': 99999.0,
      'date': '2025-03-31T10:00:00.000',
      'created_at': now,
      'updated_at': now,
      'description': 'Previous FY Salary',
      'status': 'completed',
      'is_deleted': 0,
    });
    // Other user's transaction
    await db.insert(DatabaseTables.transactions, {
      'id': 't_u2',
      'source_account_id': 'a2',
      'category_id': 'cat_sal',
      'type': 'income',
      'amount': 500000.0,
      'date': '2025-06-01T10:00:00.000',
      'created_at': now,
      'updated_at': now,
      'description': 'Other User Salary',
      'status': 'completed',
      'is_deleted': 0,
    });

    return appDb;
  }

  test('computes FY summary, separates actual vs estimate, warns unclassified, isolates users', () async {
    final appDb = await seedDb();
    try {
      final repo = TaxPlanningRepository(appDb);
      await repo.upsertTag(
        ownerId: 'u1',
        categoryId: 'cat_sal',
        taxClassification: 'taxable_income',
      );
      await repo.upsertTag(
        ownerId: 'u1',
        categoryId: 'cat_80c',
        taxClassification: 'deductible_expense',
        sectionLabel: '80C',
      );

      final summaries = await repo.generateFinancialYearSummary(
        ownerId: 'u1',
        financialYearStartYear: 2025,
        financialYearStartMonth: 4,
        assumedEffectiveRatePercent: 10.0,
      );

      expect(summaries, hasLength(1));
      final inr = summaries.single;
      expect(inr.currencyCode, 'INR');
      expect(inr.taxableIncomeActual, closeTo(100000.0, 0.01));
      expect(inr.deductibleExpenseActual, closeTo(20000.0, 0.01));
      expect(inr.unclassifiedExpenseActual, closeTo(5000.0, 0.01));
      expect(inr.estimatedTaxableBase, closeTo(80000.0, 0.01));
      expect(inr.estimatedGrossTax, closeTo(8000.0, 0.01));
      expect(inr.warnings, isNotEmpty);

      // u2 must not see u1's tags or totals
      final u2Summaries = await repo.generateFinancialYearSummary(
        ownerId: 'u2',
        financialYearStartYear: 2025,
        financialYearStartMonth: 4,
      );
      expect(u2Summaries.single.taxableIncomeActual, 0);
      expect(u2Summaries.single.unclassifiedIncomeActual, closeTo(500000.0, 0.01));
    } finally {
      await appDb.close();
    }
  });

  test('validates financial year month and assumed rate bounds', () async {
    final appDb = await seedDb();
    try {
      final repo = TaxPlanningRepository(appDb);
      expect(
        () => TaxPlanningRepository.financialYearBounds(2025, 13),
        throwsArgumentError,
      );
      await expectLater(
        repo.generateFinancialYearSummary(
          ownerId: 'u1',
          financialYearStartYear: 2025,
          financialYearStartMonth: 4,
          assumedEffectiveRatePercent: 120.0,
        ),
        throwsArgumentError,
      );
    } finally {
      await appDb.close();
    }
  });
}
