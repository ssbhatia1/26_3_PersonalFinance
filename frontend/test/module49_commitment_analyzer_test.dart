import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/commitments/data/repositories/commitment_analyzer_repository.dart';
import 'package:personal_finance/features/commitments/presentation/providers/commitment_analyzer_provider.dart';
import 'package:personal_finance/features/commitments/presentation/screens/commitment_analyzer_screen.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<AppDatabase> seedCommitmentsDb({bool registerTearDown = true}) async {
    SharedPreferences.setMockInitialValues({});
    final appDb = AppDatabase.inMemory();
    if (registerTearDown) {
      addTearDown(appDb.close);
    }
    final db = await appDb.database;
    const now = '2026-12-28T00:00:00.000Z';

    for (final id in ['u1', 'u2']) {
      await db.insert(DatabaseTables.users, {
        'id': id,
        'username': 'cm_$id',
        'full_name': 'User $id',
        'email': '$id@commitments.test',
        'password_hash': 'h_$id',
        'salt': 's_$id',
        'created_at': now,
        'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_u1_inr',
      'user_id': 'u1',
      'account_token': 'tok_u1_inr',
      'name': 'U1 INR',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 10000.0,
      'current_balance': 10000.0,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_u1_usd',
      'user_id': 'u1',
      'account_token': 'tok_u1_usd',
      'name': 'U1 USD',
      'type': 'bank',
      'currency': 'USD',
      'opening_balance': 500.0,
      'current_balance': 500.0,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_u2_eur',
      'user_id': 'u2',
      'account_token': 'tok_u2_eur',
      'name': 'U2 EUR',
      'type': 'bank',
      'currency': 'EUR',
      'opening_balance': 200.0,
      'current_balance': 200.0,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // Duplicate Netflix schedules & 1 paused Gym schedule
    await db.insert(DatabaseTables.recurringTransactions, {
      'id': 'rec_1',
      'title': 'Netflix',
      'source_account_id': 'acc_u1_inr',
      'type': 'expense',
      'amount': 649.0,
      'frequency': 'monthly',
      'interval_count': 1,
      'interval_unit': 'month',
      'start_date': '2026-01-01',
      'next_execution_date': '2027-01-01',
      'is_active': 1,
      'is_flexible_amount': 0,
    });
    await db.insert(DatabaseTables.recurringTransactions, {
      'id': 'rec_2',
      'title': 'Netflix!',
      'source_account_id': 'acc_u1_inr',
      'type': 'expense',
      'amount': 649.0,
      'frequency': 'monthly',
      'interval_count': 1,
      'interval_unit': 'month',
      'start_date': '2026-02-01',
      'next_execution_date': '2027-01-01',
      'is_active': 1,
      'is_flexible_amount': 0,
    });
    await db.insert(DatabaseTables.recurringTransactions, {
      'id': 'rec_3',
      'title': 'Gym',
      'source_account_id': 'acc_u1_inr',
      'type': 'expense',
      'amount': 1500.0,
      'frequency': 'monthly',
      'interval_count': 1,
      'interval_unit': 'month',
      'start_date': '2026-01-01',
      'next_execution_date': '2027-01-01',
      'is_active': 0,
      'is_flexible_amount': 0,
    });

    // Inferred USD subscription with changed amount
    await db.insert(DatabaseTables.transactions, {
      'id': 'tx_1',
      'source_account_id': 'acc_u1_usd',
      'type': 'expense',
      'amount': 9.99,
      'date': '2026-10-15T10:00:00.000Z',
      'description': 'iCloud+',
      'payee_payer': 'Apple',
      'status': 'completed',
      'is_deleted': 0,
      'created_at': now,
      'updated_at': now,
    });
    await db.insert(DatabaseTables.transactions, {
      'id': 'tx_2',
      'source_account_id': 'acc_u1_usd',
      'type': 'expense',
      'amount': 12.99,
      'date': '2026-11-15T10:00:00.000Z',
      'description': 'iCloud+',
      'payee_payer': 'Apple',
      'status': 'completed',
      'is_deleted': 0,
      'created_at': now,
      'updated_at': now,
    });

    // Irregular false positive in INR
    await db.insert(DatabaseTables.transactions, {
      'id': 'tx_3',
      'source_account_id': 'acc_u1_inr',
      'type': 'expense',
      'amount': 250.0,
      'date': '2026-12-01T10:00:00.000Z',
      'description': 'Coffee',
      'payee_payer': 'Cafe',
      'status': 'completed',
      'is_deleted': 0,
      'created_at': now,
      'updated_at': now,
    });
    await db.insert(DatabaseTables.transactions, {
      'id': 'tx_4',
      'source_account_id': 'acc_u1_inr',
      'type': 'expense',
      'amount': 250.0,
      'date': '2026-12-03T10:00:00.000Z',
      'description': 'Coffee',
      'payee_payer': 'Cafe',
      'status': 'completed',
      'is_deleted': 0,
      'created_at': now,
      'updated_at': now,
    });

    return appDb;
  }

  test(
    'detects duplicates, paused schedules, amount changes, false-positive dismissal, and leaves ledger unchanged',
    () async {
      final appDb = await seedCommitmentsDb();
      final db = await appDb.database;
      final repo = CommitmentAnalyzerRepository(dbManager: appDb);

      final initialTxCount =
          (await db.rawQuery(
                'SELECT COUNT(*) AS cnt FROM ${DatabaseTables.transactions}',
              ))
              .first['cnt']
              as int;

      final analysis = await repo.analyze(ownerId: 'u1');
      expect(analysis.duplicateGroups, hasLength(1));
      expect(analysis.duplicateGroups.single.merchantKey, 'netflix');

      final inr = analysis.currencySummaries.firstWhere(
        (s) => s.currencyCode == 'INR',
      );
      expect(inr.pausedCount, 1);
      expect(inr.monthlyCommitmentAmount, 1548.0); // 649 + 649 + 250

      final usd = analysis.currencySummaries.firstWhere(
        (s) => s.currencyCode == 'USD',
      );
      expect(usd.monthlyCommitmentAmount, 12.99);

      expect(
        analysis.commitments.any((c) => c.status == 'amount_changed'),
        isTrue,
      );

      // Dismiss false positive ("inferred:INR:cafe") and confirm Apple
      await repo.dismissFalsePositive(
        ownerId: 'u1',
        itemKey: 'inferred:INR:cafe',
      );
      await repo.confirmCommitment(
        ownerId: 'u1',
        itemKey: 'inferred:USD:apple',
      );

      final updated = await repo.analyze(ownerId: 'u1');
      expect(
        updated.commitments.any((c) => c.id == 'inferred:INR:cafe'),
        isFalse,
      );
      expect(
        updated.commitments
            .firstWhere((c) => c.id == 'inferred:USD:apple')
            .status,
        'confirmed',
      );

      await repo.clearReviewOverrides(ownerId: 'u1');
      final restored = await repo.analyze(ownerId: 'u1');
      expect(
        restored.commitments.any((c) => c.id == 'inferred:INR:cafe'),
        isTrue,
      );

      // Owner isolation: u2 sees nothing from u1
      final u2Analysis = await repo.analyze(ownerId: 'u2');
      expect(u2Analysis.commitments, isEmpty);

      // Read-only guarantee: transaction count unchanged
      final finalTxCount =
          (await db.rawQuery(
                'SELECT COUNT(*) AS cnt FROM ${DatabaseTables.transactions}',
              ))
              .first['cnt']
              as int;
      expect(finalTxCount, initialTxCount);
    },
  );

  testWidgets('CommitmentAnalyzerScreen renders currency summary and warnings', (
    tester,
  ) async {
    late AppDatabase appDb;
    late CommitmentAnalyzerRepository repo;
    late CommitmentAnalyzerNotifier notifier;

    await tester.runAsync(() async {
      appDb = await seedCommitmentsDb(registerTearDown: false);
      repo = CommitmentAnalyzerRepository(dbManager: appDb);
      notifier = CommitmentAnalyzerNotifier(
        repository: repo,
        ownerId: 'u1',
        autoLoad: false,
      );
      await notifier.load();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(appDb),
          commitmentAnalyzerRepositoryProvider.overrideWithValue(repo),
          commitmentAnalyzerProvider.overrideWith((ref) => notifier),
        ],
        child: const MaterialApp(home: CommitmentAnalyzerScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Subscriptions & Commitments'), findsOneWidget);
    expect(find.text('Commitment Summary by Currency'), findsOneWidget);
    expect(find.text('Duplicate Schedule Warnings'), findsOneWidget);
    expect(find.text('Detected Commitments'), findsOneWidget);
    expect(
      find.text(
        'Analysis is read-only and never creates or deletes ledger entries automatically.',
      ),
      findsOneWidget,
    );

    await tester.runAsync(() => appDb.close());
  });
}
