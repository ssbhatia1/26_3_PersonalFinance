import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/core/utils/currency_formatter.dart';
import 'package:personal_finance/features/multi_currency/data/repositories/multi_currency_repository.dart';
import 'package:personal_finance/features/multi_currency/data/models/exchange_rate.dart';
import 'package:personal_finance/features/multi_currency/presentation/providers/multi_currency_provider.dart';
import 'package:personal_finance/features/multi_currency/presentation/screens/multi_currency_screen.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<AppDatabase> seedDb({bool registerTearDown = true}) async {
    final appDb = AppDatabase.inMemory();
    if (registerTearDown) {
      addTearDown(appDb.close);
    }
    final db = await appDb.database;
    const now = '2026-12-28T00:00:00.000Z';

    for (final id in ['u1', 'u2']) {
      await db.insert(DatabaseTables.users, {
        'id': id,
        'username': 'mc_$id',
        'full_name': 'User $id',
        'email': '$id@mc.test',
        'password_hash': 'h_$id',
        'salt': 's_$id',
        'created_at': now,
        'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_u1_usd',
      'user_id': 'u1',
      'account_token': 'tok_u1_usd',
      'name': 'U1 USD',
      'type': 'bank',
      'currency': 'USD',
      'opening_balance': 100.50,
      'current_balance': 100.50,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_u1_jpy',
      'user_id': 'u1',
      'account_token': 'tok_u1_jpy',
      'name': 'U1 JPY',
      'type': 'cash',
      'currency': 'JPY',
      'opening_balance': 5000,
      'current_balance': 5000,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await db.insert(DatabaseTables.accounts, {
      'id': 'acc_u2_eur',
      'user_id': 'u2',
      'account_token': 'tok_u2_eur',
      'name': 'U2 EUR',
      'type': 'bank',
      'currency': 'EUR',
      'opening_balance': 999.0,
      'current_balance': 999.0,
      'status': 'active',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    return appDb;
  }

  test('v20 schema creates exchange_rates with FK enforcement', () async {
    final appDb = await seedDb();
    final db = await appDb.database;

    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'exchange_rates'",
    );
    expect(tables, hasLength(1));

    await expectLater(
      db.insert(DatabaseTables.exchangeRates, {
        'id': 'fx_bad_owner',
        'owner_id': 'missing_user',
        'base_currency': 'USD',
        'quote_currency': 'INR',
        'rate': 84.5,
        'source': 'Manual',
        'effective_at_utc': '2026-12-28T10:00:00.000Z',
        'created_at': '2026-12-28T10:00:00.000Z',
        'updated_at': '2026-12-28T10:00:00.000Z',
      }),
      throwsException,
    );

    await appDb.close();
  });

  test(
    'conversion respects 0/2/3 decimal currencies, provenance, and stale checks',
    () async {
      final appDb = await seedDb();
      final now = DateTime.utc(2026, 12, 28, 12, 0);
      final repo = MultiCurrencyRepository(
        dbManager: appDb,
        maxRateAge: const Duration(hours: 24),
        nowProvider: () => now,
      );

      await repo.upsertRate(
        ownerId: 'u1',
        baseCurrency: 'USD',
        quoteCurrency: 'JPY',
        rate: 151.255,
        source: 'ECB',
        effectiveAtUtc: now.subtract(const Duration(hours: 1)),
      );
      await repo.upsertRate(
        ownerId: 'u1',
        baseCurrency: 'USD',
        quoteCurrency: 'BHD',
        rate: 0.3769,
        source: 'CBB',
        effectiveAtUtc: now.subtract(const Duration(hours: 2)),
      );
      await repo.upsertRate(
        ownerId: 'u1',
        baseCurrency: 'USD',
        quoteCurrency: 'INR',
        rate: 84.5,
        source: 'Manual',
        effectiveAtUtc: now.subtract(const Duration(hours: 30)),
      );

      final jpy = await repo.convertAmount(
        ownerId: 'u1',
        amount: 10.0,
        fromCurrency: 'USD',
        toCurrency: 'JPY',
      );
      expect(jpy.convertedMinorUnits, 1513);
      expect(jpy.convertedAmount, 1513.0);
      expect(jpy.source, 'ECB');
      expect(jpy.isStale, isFalse);

      final bhd = await repo.convertAmount(
        ownerId: 'u1',
        amount: 10.0,
        fromCurrency: 'USD',
        toCurrency: 'BHD',
      );
      expect(bhd.convertedMinorUnits, 3769);
      expect(bhd.convertedAmount, 3.769);

      final same = await repo.convertAmount(
        ownerId: 'u1',
        amount: 42.75,
        fromCurrency: 'USD',
        toCurrency: 'USD',
      );
      expect(same.originalAmount, 42.75);
      expect(same.convertedAmount, 42.75);
      expect(same.source, 'identity');

      await expectLater(
        repo.convertAmount(
          ownerId: 'u1',
          amount: 100,
          fromCurrency: 'USD',
          toCurrency: 'INR',
        ),
        throwsStateError,
      );

      final allowedStale = await repo.convertAmount(
        ownerId: 'u1',
        amount: 100,
        fromCurrency: 'USD',
        toCurrency: 'INR',
        allowStaleRate: true,
      );
      expect(allowedStale.isStale, isTrue);
      expect(allowedStale.convertedAmount, 8450.0);

      await expectLater(
        repo.convertAmount(
          ownerId: 'u1',
          amount: 100,
          fromCurrency: 'EUR',
          toCurrency: 'INR',
        ),
        throwsStateError,
      );

      await appDb.close();
    },
  );

  test('exchange rate is stale exactly at the configured maximum age', () {
    final now = DateTime.utc(2026, 12, 28, 12);
    final rate = ExchangeRate(
      id: 'fx_boundary',
      ownerId: 'u1',
      baseCurrency: 'USD',
      quoteCurrency: 'INR',
      rate: 84.0,
      source: 'Test',
      effectiveAtUtc: now.subtract(const Duration(hours: 24)),
      createdAt: now,
      updatedAt: now,
    );

    expect(rate.isStaleAt(now, const Duration(hours: 24)), isTrue);
  });

  test(
    'owner isolation and currency-grouped balance summaries never mix currencies',
    () async {
      final appDb = await seedDb();
      final repo = MultiCurrencyRepository(dbManager: appDb);

      await repo.upsertRate(
        ownerId: 'u1',
        baseCurrency: 'USD',
        quoteCurrency: 'INR',
        rate: 84.0,
        source: 'Manual',
      );

      expect(await repo.getRates(ownerId: 'u1'), hasLength(1));
      expect(await repo.getRates(ownerId: 'u2'), isEmpty);

      final u1Summaries = await repo.getCurrencyBalanceSummaries(ownerId: 'u1');
      expect(u1Summaries.map((s) => s.currency).toList(), ['JPY', 'USD']);
      expect(u1Summaries[0].totalMinorUnits, 5000);
      expect(u1Summaries[1].totalMinorUnits, 10050);

      expect(CurrencyFormatter.formatCurrency(1513, 'JPY'), '¥1,513');
      expect(CurrencyFormatter.formatCurrency(3.769, 'BHD'), 'BHD 3.769');
      expect(CurrencyFormatter.formatCurrency(100.5, 'USD'), r'$100.50');

      await appDb.close();
    },
  );

  testWidgets('MultiCurrencyScreen renders grouped balances and converter', (
    tester,
  ) async {
    late AppDatabase appDb;
    late MultiCurrencyRepository repo;
    late MultiCurrencyNotifier notifier;

    await tester.runAsync(() async {
      appDb = await seedDb(registerTearDown: false);
      repo = MultiCurrencyRepository(dbManager: appDb);
      notifier = MultiCurrencyNotifier(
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
          multiCurrencyRepositoryProvider.overrideWithValue(repo),
          multiCurrencyProvider.overrideWith((ref) => notifier),
        ],
        child: const MaterialApp(home: MultiCurrencyScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Multi-Currency'), findsOneWidget);
    expect(find.text('Account Balances by Currency'), findsOneWidget);
    expect(find.text('Explicit Currency Converter'), findsOneWidget);
    expect(find.text('Convert Using Recorded Rate'), findsOneWidget);
    expect(find.text(r'$100.50'), findsOneWidget);
    expect(find.text('¥5,000'), findsOneWidget);

    await tester.runAsync(() => appDb.close());
  });
}
