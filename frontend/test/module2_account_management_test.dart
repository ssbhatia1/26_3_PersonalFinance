import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_migrations.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/accounts/data/models/account.dart';
import 'package:personal_finance/features/accounts/data/models/account_validation.dart';
import 'package:personal_finance/features/accounts/data/repositories/account_repository.dart';
import 'package:personal_finance/features/accounts/presentation/providers/account_detail_provider.dart';
import 'package:personal_finance/features/accounts/presentation/providers/account_provider.dart';
import 'package:personal_finance/features/accounts/presentation/screens/account_detail_screen.dart';
import 'package:personal_finance/features/accounts/presentation/screens/accounts_screen.dart';
import 'package:personal_finance/features/accounts/presentation/widgets/account_form_dialog.dart';
import 'package:personal_finance/features/accounts/presentation/widgets/delete_account_dialog.dart';
import 'package:personal_finance/features/authentication/data/models/user.dart';
import 'package:personal_finance/features/authentication/data/session_token_storage.dart';
import 'package:personal_finance/features/authentication/presentation/providers/auth_provider.dart';
import 'package:personal_finance/features/categories/data/models/category.dart';
import 'package:personal_finance/features/categories/data/repositories/category_repository.dart';
import 'package:personal_finance/features/settings/presentation/providers/settings_provider.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';
import 'package:personal_finance/features/transactions/data/repositories/transaction_repository.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _InMemorySessionTokenStorage implements SessionTokenStorage {
  String? _token;

  @override
  Future<void> delete() async {
    _token = null;
  }

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String token) async {
    _token = token;
  }
}

class _FixedAuthNotifier extends AuthNotifier {
  final User _user;
  _FixedAuthNotifier(this._user);

  @override
  AuthState build() => AuthState(user: _user);
}

class _FixedSettingsNotifier extends SettingsNotifier {
  @override
  SettingsState build() => const SettingsState(currency: '₹');

  @override
  Future<void> loadSettings() async {}
}

class _LoadingAccountNotifier extends AccountNotifier {
  @override
  AccountState build() => const AccountState(isLoading: true);

  @override
  Future<void> loadAccounts({String? userId, String? sessionToken}) async {}
}

class _ErrorAccountNotifier extends AccountNotifier {
  @override
  AccountState build() => const AccountState(
    isLoading: false,
    error: 'Simulated SQLite read failure',
  );

  @override
  Future<void> loadAccounts({String? userId, String? sessionToken}) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Module 2 Validation & Currency Precision', () {
    test(
      'supports all 15 canonical account types and legacy alias canonicalization',
      () {
        expect(AccountValidation.displayAccountTypes.length, equals(15));
        expect(
          AccountValidation.displayAccountTypes,
          containsAll([
            'Bank Account',
            'Savings Account',
            'Current Account',
            'Salary Account',
            'Cash',
            'Credit Card',
            'Debit Card',
            'UPI / Digital Wallet',
            'Fixed Deposit',
            'Recurring Deposit',
            'Investment Account',
            'Loan Account',
            'Money Lent',
            'Money Borrowed',
            'Other',
          ]),
        );

        expect(
          AccountValidation.canonicalizeType('checking'),
          equals('Bank Account'),
        );
        expect(
          AccountValidation.canonicalizeType('upi'),
          equals('UPI / Digital Wallet'),
        );
        expect(
          AccountValidation.canonicalizeType('debit_card'),
          equals('Debit Card'),
        );
        expect(
          AccountValidation.canonicalizeType('fd'),
          equals('Fixed Deposit'),
        );
        expect(AccountValidation.normalizeStatus('inactive'), equals('closed'));
        expect(AccountValidation.normalizeStatus('FROZEN'), equals('frozen'));

        expect(
          () => AccountValidation.canonicalizeType('unknown_crypto_vault'),
          throwsA(isA<AccountValidationException>()),
        );
        expect(
          () => AccountValidation.normalizeStatus('pending_approval'),
          throwsA(isA<AccountValidationException>()),
        );
      },
    );

    test(
      'validates names, currencies, decimal precision, credit limit, and interest rate',
      () {
        expect(
          () => AccountValidation.validateName('   '),
          throwsA(isA<AccountValidationException>()),
        );
        expect(
          () => AccountValidation.validateName('A' * 161),
          throwsA(isA<AccountValidationException>()),
        );
        expect(AccountValidation.validateCurrencyCode('usd'), equals('USD'));
        expect(
          () => AccountValidation.validateCurrencyCode('XXX'),
          throwsA(isA<AccountValidationException>()),
        );
        expect(
          () => AccountValidation.validateCurrencyCode('US'),
          throwsA(isA<AccountValidationException>()),
        );

        // Zero-digit JPY vs two-digit INR vs three-digit KWD
        expect(AccountValidation.decimalDigitsForCurrency('JPY'), equals(0));
        expect(AccountValidation.decimalDigitsForCurrency('INR'), equals(2));
        expect(AccountValidation.decimalDigitsForCurrency('KWD'), equals(3));

        expect(AccountValidation.parseFinancialAmount('1500.5', 'JPY'), isNull);
        expect(
          AccountValidation.parseFinancialAmount('1500', 'JPY'),
          equals(1500.0),
        );
        expect(
          AccountValidation.parseFinancialAmount('12.345', 'KWD'),
          equals(12.345),
        );
        expect(
          AccountValidation.parseFinancialAmount('12.3456', 'KWD'),
          isNull,
        );

        expect(AccountValidation.toMinorUnits(10.25, 'INR'), equals(1025));
        expect(AccountValidation.fromMinorUnits(1025, 'INR'), equals(10.25));
        expect(AccountValidation.toMinorUnits(10.255, 'KWD'), equals(10255));
        expect(AccountValidation.toMinorUnits(500, 'JPY'), equals(500));

        expect(
          () => AccountValidation.validateCreditLimit(-1, 'INR'),
          throwsA(isA<AccountValidationException>()),
        );
        expect(
          () => AccountValidation.validateInterestRate(1000),
          throwsA(isA<AccountValidationException>()),
        );
        expect(AccountValidation.validateInterestRate(7.255), equals(7.255));
      },
    );
  });

  group('Module 2 Repository, Integrity & Local-First Behavior', () {
    late AppDatabase testDb;
    late AccountRepository accountRepo;
    late TransactionRepository txRepo;
    late CategoryRepository categoryRepo;

    setUp(() async {
      testDb = AppDatabase.inMemory();
      accountRepo = AccountRepository(testDb);
      txRepo = TransactionRepository(testDb);
      categoryRepo = CategoryRepository(testDb);
      await categoryRepo.createCategory(
        const Category(
          id: 'cat_misc',
          name: 'Misc',
          type: 'expense',
          icon: 'category',
          color: '0xFF10B981',
        ),
      );
    });

    tearDown(() async {
      await testDb.close();
    });

    test(
      'enforces immutable currency/openingBalance/currentBalance on update and rejects duplicate IDs',
      () async {
        const checking = Account(
          id: 'acc_immutable',
          userId: 'usr_demo_primary',
          name: 'Primary Checking',
          type: 'checking',
          openingBalance: 1000.0,
          currentBalance: 1000.0,
          currency: 'USD',
        );
        await accountRepo.createAccount(checking);

        // Duplicate ID must fail cleanly
        await expectLater(
          () => accountRepo.createAccount(checking),
          throwsA(isA<AccountValidationException>()),
        );

        final created = await accountRepo.getAccountById('acc_immutable');
        expect(created?.type, equals('Bank Account'));

        // Changing immutable currency / openingBalance / currentBalance must throw
        await expectLater(
          () => accountRepo.updateAccount(created!.copyWith(currency: 'EUR')),
          throwsA(isA<AccountValidationException>()),
        );
        await expectLater(
          () => accountRepo.updateAccount(
            created!.copyWith(openingBalance: 2000.0),
          ),
          throwsA(isA<AccountValidationException>()),
        );
        await expectLater(
          () => accountRepo.updateAccount(
            created!.copyWith(currentBalance: 2500.0),
          ),
          throwsA(isA<AccountValidationException>()),
        );

        // Valid metadata update succeeds
        await accountRepo.updateAccount(
          created!.copyWith(
            name: 'Renamed Checking',
            institution: 'Citibank',
            creditLimit: 500.0,
          ),
        );
        final updated = await accountRepo.getAccountById('acc_immutable');
        expect(updated?.name, equals('Renamed Checking'));
        expect(updated?.institution, equals('Citibank'));
        expect(updated?.currency, equals('USD'));
        expect(updated?.currentBalance, equals(1000.0));
      },
    );

    test(
      'reconcileAccount verifies ledger sum and blocks transactions on frozen/closed accounts',
      () async {
        const acc = Account(
          id: 'acc_recon',
          userId: 'usr_demo_primary',
          name: 'Ledger Account',
          type: 'Savings Account',
          openingBalance: 5000.0,
          currentBalance: 5000.0,
          currency: 'INR',
        );
        await accountRepo.createAccount(acc);

        final now = DateTime(2026, 6, 15, 10, 0);
        await txRepo.createTransaction(
          TransactionModel(
            id: 'tx_inc',
            sourceAccountId: acc.id,
            type: 'income',
            amount: 2500.0,
            date: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
        await txRepo.createTransaction(
          TransactionModel(
            id: 'tx_exp',
            sourceAccountId: acc.id,
            type: 'expense',
            categoryId: 'cat_misc',
            amount: 750.25,
            date: now.add(const Duration(minutes: 1)),
            createdAt: now,
            updatedAt: now,
          ),
        );
        // Pending transaction must NOT alter current balance
        await txRepo.createTransaction(
          TransactionModel(
            id: 'tx_pending',
            sourceAccountId: acc.id,
            type: 'expense',
            categoryId: 'cat_misc',
            amount: 999.0,
            status: 'pending',
            date: now.add(const Duration(minutes: 2)),
            createdAt: now,
            updatedAt: now,
          ),
        );

        final recon = await accountRepo.reconcileAccount(acc.id);
        expect(recon.isReconciled, isTrue);
        expect(recon.expectedCurrentBalance, equals(6749.75));
        expect(recon.storedCurrentBalance, equals(6749.75));

        // Freeze account: new transactions and adjustments must be rejected
        await accountRepo.updateAccountStatus(acc.id, 'frozen');
        await expectLater(
          () => txRepo.createTransaction(
            TransactionModel(
              id: 'tx_blocked_frozen',
              sourceAccountId: acc.id,
              type: 'expense',
              categoryId: 'cat_misc',
              amount: 100.0,
              date: now,
              createdAt: now,
              updatedAt: now,
            ),
          ),
          throwsA(isA<StateError>()),
        );
        await expectLater(
          () => accountRepo.adjustAccountBalance(
            accountId: acc.id,
            newBalance: 7000.0,
            reason: 'Should fail while frozen',
          ),
          throwsA(isA<AccountValidationException>()),
        );

        // Re-activate and confirm adjustment creates reconciliation-consistent adjustment tx
        await accountRepo.updateAccountStatus(acc.id, 'active');
        await accountRepo.adjustAccountBalance(
          accountId: acc.id,
          newBalance: 7000.0,
          reason: 'Bank interest',
        );
        final afterAdj = await accountRepo.reconcileAccount(acc.id);
        expect(afterAdj.isReconciled, isTrue);
        expect(afterAdj.storedCurrentBalance, equals(7000.0));
        expect(afterAdj.adjustmentCount, equals(1));
      },
    );

    test(
      'uses currency minor units for transaction edits and deletes and rejects cross-owner or cross-currency transfers',
      () async {
        const source = Account(
          id: 'acc_kwd_source',
          userId: 'usr_demo_primary',
          name: 'KWD wallet',
          type: 'Cash',
          openingBalance: 10,
          currentBalance: 10,
          currency: 'KWD',
        );
        const destination = Account(
          id: 'acc_kwd_destination',
          userId: 'usr_demo_primary',
          name: 'KWD bank',
          type: 'Bank Account',
          openingBalance: 0,
          currentBalance: 0,
          currency: 'KWD',
        );
        const usd = Account(
          id: 'acc_usd_destination',
          userId: 'usr_demo_primary',
          name: 'USD account',
          type: 'Bank Account',
          openingBalance: 0,
          currentBalance: 0,
          currency: 'USD',
        );
        await accountRepo.createAccount(source);
        await accountRepo.createAccount(destination);
        await accountRepo.createAccount(usd);

        final now = DateTime(2026, 12, 25, 10);
        final income = TransactionModel(
          id: 'tx_kwd_precision',
          sourceAccountId: source.id,
          type: 'income',
          amount: 1.234,
          date: now,
          createdAt: now,
          updatedAt: now,
        );
        await txRepo.createTransaction(income);
        expect(
          (await accountRepo.getAccountById(source.id))?.currentBalance,
          closeTo(11.234, 0.000001),
        );

        await txRepo.updateTransaction(
          income.copyWith(
            type: 'expense',
            amount: 0.005,
            updatedAt: now.add(const Duration(minutes: 1)),
          ),
        );
        expect(
          (await accountRepo.getAccountById(source.id))?.currentBalance,
          closeTo(9.995, 0.000001),
        );
        await txRepo.deleteTransaction(income.id);
        expect(
          (await accountRepo.getAccountById(source.id))?.currentBalance,
          closeTo(10, 0.000001),
        );

        final crossCurrencyTransfer = TransactionModel(
          id: 'tx_cross_currency',
          sourceAccountId: source.id,
          destinationAccountId: usd.id,
          type: 'transfer',
          amount: 1,
          date: now,
          createdAt: now,
          updatedAt: now,
        );
        await expectLater(
          () => txRepo.createTransaction(crossCurrencyTransfer),
          throwsA(isA<StateError>()),
        );
        expect(
          (await accountRepo.getAccountById(source.id))?.currentBalance,
          closeTo(10, 0.000001),
        );
        expect(
          (await accountRepo.getAccountById(usd.id))?.currentBalance,
          equals(0),
        );

        final db = await testDb.database;
        await db.insert('users', {
          'id': 'usr_foreign_transfer',
          'email': 'foreign@example.com',
          'username': 'foreign_transfer',
          'full_name': 'Foreign Transfer',
          'password_hash': 'hash',
          'salt': 'salt',
          'created_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        });
        const foreign = Account(
          id: 'acc_kwd_foreign',
          userId: 'usr_foreign_transfer',
          name: 'Foreign KWD',
          type: 'Cash',
          openingBalance: 0,
          currentBalance: 0,
          currency: 'KWD',
        );
        await accountRepo.createAccount(foreign);
        await expectLater(
          () => txRepo.createTransaction(
            TransactionModel(
              id: 'tx_cross_owner',
              sourceAccountId: source.id,
              destinationAccountId: foreign.id,
              type: 'transfer',
              amount: 1,
              date: now,
              createdAt: now,
              updatedAt: now,
            ),
          ),
          throwsA(isA<StateError>()),
        );
        expect(
          (await accountRepo.getAccountById(source.id))?.currentBalance,
          closeTo(10, 0.000001),
        );
        expect(
          (await accountRepo.getAccountById(foreign.id))?.currentBalance,
          equals(0),
        );
      },
    );

    test(
      'isolates accounts per local user and tracks sync outbox status',
      () async {
        final db = await testDb.database;
        await db.insert('users', {
          'id': 'usr_isolated_b',
          'email': 'b@example.com',
          'username': 'user_b',
          'full_name': 'User B',
          'password_hash': 'hash',
          'salt': 'salt',
          'created_at': DateTime.now().toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        });

        const accA = Account(
          id: 'acc_user_a',
          userId: 'usr_demo_primary',
          name: 'User A Debit Card',
          type: 'Debit Card',
          openingBalance: 400.0,
          currentBalance: 400.0,
          currency: 'USD',
        );
        const accB = Account(
          id: 'acc_user_b',
          userId: 'usr_isolated_b',
          name: 'User B Cash',
          type: 'Cash',
          openingBalance: 250.0,
          currentBalance: 250.0,
          currency: 'EUR',
        );

        await accountRepo.createAccount(accA);
        await accountRepo.createAccount(accB);

        final userAAccounts = await accountRepo.getAllAccounts(
          userId: 'usr_demo_primary',
        );
        expect(userAAccounts.map((a) => a.id), equals(['acc_user_a']));

        final userBAccounts = await accountRepo.getAllAccounts(
          userId: 'usr_isolated_b',
        );
        expect(userBAccounts.map((a) => a.id), equals(['acc_user_b']));

        // Cross-user lookup must return null
        final createdB = await accountRepo.getAccountById(
          'acc_user_b',
          userId: 'usr_isolated_b',
        );
        expect(createdB, isNotNull);
        expect(
          await accountRepo.getAccountById(
            'acc_user_b',
            userId: 'usr_demo_primary',
          ),
          isNull,
        );
        expect(
          await accountRepo.getAccountByToken(
            createdB!.token,
            userId: 'usr_demo_primary',
          ),
          isNull,
        );
        expect(
          (await accountRepo.getAccountByToken(
            createdB.token,
            userId: 'usr_isolated_b',
          ))?.id,
          equals('acc_user_b'),
        );

        // Unlinked local-only user has no linked outbox rows
        expect(
          await accountRepo.getAccountSyncStatuses(userId: 'usr_demo_primary'),
          isEmpty,
        );

        // Once linked via devices + sync_account_links, account writes queue pending status
        final nowIso = DateTime.now().toIso8601String();
        await db.insert('devices', {
          'id': 'dev_sync_test_1',
          'owner_id': 'usr_demo_primary',
          'platform': 'windows',
          'created_at': nowIso,
        });
        await db.insert('sync_account_links', {
          'local_owner_id': 'usr_demo_primary',
          'remote_owner_id': 'remote_usr_1',
          'device_id': 'dev_sync_test_1',
          'linked_at': nowIso,
          'updated_at': nowIso,
        });
        await accountRepo.createAccount(
          const Account(
            id: 'acc_user_a_linked',
            userId: 'usr_demo_primary',
            name: 'Linked Checking',
            type: 'Bank Account',
            openingBalance: 100.0,
            currentBalance: 100.0,
            currency: 'INR',
          ),
        );

        final syncStatuses = await accountRepo.getAccountSyncStatuses(
          userId: 'usr_demo_primary',
        );
        expect(syncStatuses['acc_user_a_linked'], equals('pending'));
      },
    );

    test(
      'blocks soft deletion while a household account share remains active',
      () async {
        const account = Account(
          id: 'acc_shared',
          userId: 'usr_demo_primary',
          name: 'Shared cash',
          type: 'Cash',
          openingBalance: 45,
          currentBalance: 45,
          currency: 'USD',
        );
        await accountRepo.createAccount(account);
        final db = await testDb.database;
        final now = DateTime.now().toIso8601String();
        await db.insert('households', {
          'id': 'household_shared',
          'name': 'Shared household',
          'created_by_user_id': 'usr_demo_primary',
          'created_at': now,
          'updated_at': now,
        });
        await db.insert('household_account_shares', {
          'id': 'share_acc_shared',
          'household_id': 'household_shared',
          'account_id': account.id,
          'owner_user_id': 'usr_demo_primary',
          'permission': 'view',
          'shared_at': now,
          'revoked_at': null,
        });

        expect(
          (await accountRepo.getAccountTransactionStats(
            account.id,
          ))['referenceBreakdown']['householdShares'],
          equals(1),
        );
        await expectLater(
          () => accountRepo.deleteAccount(account.id),
          throwsA(isA<AccountHasHistoryException>()),
        );
        expect(
          (await accountRepo.getAccountById(account.id))?.isDeleted,
          isFalse,
        );
      },
    );

    test(
      'persists across database close/reopen and upgrades legacy v10 schema to v14 safely',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('pf_mod2_persist_');
        try {
          final dbPath =
              '${tempDir.path}${Platform.pathSeparator}accounts_persist.db';
          final diskDb1 = AppDatabase.atPath(dbPath);
          final repo1 = AccountRepository(diskDb1);
          await repo1.createAccount(
            const Account(
              id: 'acc_disk_1',
              userId: 'usr_demo_primary',
              name: 'Persistent Vault',
              type: 'Fixed Deposit',
              openingBalance: 50000.0,
              currentBalance: 50000.0,
              currency: 'INR',
              interestRate: 7.1,
            ),
          );
          await diskDb1.close();

          final diskDb2 = AppDatabase.atPath(dbPath);
          final repo2 = AccountRepository(diskDb2);
          final loaded = await repo2.getAccountById('acc_disk_1');
          expect(loaded, isNotNull);
          expect(loaded?.name, equals('Persistent Vault'));
          expect(loaded?.interestRate, equals(7.1));
          await diskDb2.close();

          // Legacy v10 -> v14 upgrade compatibility check
          final v10Path =
              '${tempDir.path}${Platform.pathSeparator}legacy_v10.db';
          final legacyDb = await openDatabase(
            v10Path,
            options: OpenDatabaseOptions(
              version: 10,
              onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
              onCreate: (db, version) async {
                for (final stmt in DatabaseTables.createTableStatements) {
                  await db.execute(stmt);
                }
                await DatabaseMigrations.applyV10(db);
              },
            ),
          );
          final nowIso = DateTime.now().toIso8601String();
          await legacyDb.insert('users', {
            'id': 'usr_demo_primary',
            'email': 'demo@example.com',
            'username': 'demo',
            'full_name': 'Demo',
            'password_hash': 'h',
            'salt': 's',
            'created_at': nowIso,
            'updated_at': nowIso,
          });
          await legacyDb.insert('accounts', {
            'id': 'acc_legacy_v10',
            'user_id': 'usr_demo_primary',
            'account_token': 'tok_legacy_v10',
            'name': 'Legacy Bank',
            'type': 'Bank Account',
            'opening_balance': 1234.56,
            'current_balance': 1234.56,
            'currency': 'INR',
            'status': 'active',
            'is_deleted': 0,
          });
          await legacyDb.close();

          final upgradedDb = AppDatabase.atPath(v10Path);
          final upgradedRepo = AccountRepository(upgradedDb);
          final migratedAccount = await upgradedRepo.getAccountById(
            'acc_legacy_v10',
          );
          expect(migratedAccount?.name, equals('Legacy Bank'));
          expect(migratedAccount?.currentBalance, equals(1234.56));
          await upgradedDb.close();
        } finally {
          try {
            await tempDir.delete(recursive: true);
          } catch (_) {
            // Windows FFI SQLite may retain a transient file lock immediately after close.
          }
        }
      },
    );
  });

  group('Module 2 Riverpod Providers & UI Widgets', () {
    late AppDatabase testDb;
    late _InMemorySessionTokenStorage tokenStorage;
    final now = DateTime(2026, 1, 1);
    late User testUser;

    setUp(() {
      testDb = AppDatabase.inMemory();
      tokenStorage = _InMemorySessionTokenStorage();
      testUser = User(
        id: 'usr_demo_primary',
        email: 'demo@example.com',
        username: 'demo_user',
        fullName: 'Demo User',
        passwordHash: 'hash',
        salt: 'salt',
        createdAt: now,
        updatedAt: now,
      );
    });

    tearDown(() async {
      await testDb.close();
    });

    test(
      'AccountNotifier and AccountDetailNotifier manage lifecycle, status updates, and reconciliation state',
      () async {
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(testDb),
            sessionTokenStorageProvider.overrideWithValue(tokenStorage),
            authProvider.overrideWith(() => _FixedAuthNotifier(testUser)),
            settingsProvider.overrideWith(() => _FixedSettingsNotifier()),
          ],
        );
        addTearDown(container.dispose);

        await container.read(accountProvider.notifier).loadAccounts();
        expect(container.read(accountProvider).accounts, isEmpty);

        const newAcc = Account(
          id: 'acc_prov_1',
          userId: 'usr_demo_primary',
          name: 'Provider Wallet',
          type: 'UPI / Digital Wallet',
          openingBalance: 1500.0,
          currentBalance: 1500.0,
          currency: 'USD',
        );
        await container.read(accountProvider.notifier).addAccount(newAcc);
        expect(container.read(accountProvider).accounts.length, equals(1));
        expect(container.read(accountProvider).syncStatuses, isEmpty);

        await container
            .read(accountProvider.notifier)
            .updateAccountStatus('acc_prov_1', 'frozen');
        expect(
          container.read(accountProvider).accounts.single.status,
          equals('frozen'),
        );

        await container
            .read(accountProvider.notifier)
            .updateAccountStatus('acc_prov_1', 'active');
        final detailNotifier = container.read(
          accountDetailProvider('acc_prov_1').notifier,
        );
        await detailNotifier.loadAll();
        final detailState = container.read(accountDetailProvider('acc_prov_1'));
        expect(detailState.account?.name, equals('Provider Wallet'));
        expect(detailState.reconciliation?.isReconciled, isTrue);

        await container
            .read(accountProvider.notifier)
            .archiveAccount('acc_prov_1');
        expect(
          container.read(accountProvider).accounts.single.status,
          equals('closed'),
        );
      },
    );

    test(
      'provider derives account ownership from the authenticated user and scopes mutations',
      () async {
        final db = await testDb.database;
        await db.insert('users', {
          'id': 'usr_isolated_b',
          'email': 'b@example.com',
          'username': 'user_b',
          'full_name': 'User B',
          'password_hash': 'hash',
          'salt': 'salt',
          'created_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        });

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(testDb),
            sessionTokenStorageProvider.overrideWithValue(tokenStorage),
            authProvider.overrideWith(() => _FixedAuthNotifier(testUser)),
            settingsProvider.overrideWith(() => _FixedSettingsNotifier()),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(accountProvider.notifier)
            .addAccount(
              const Account(
                id: 'acc_spoofed_owner',
                userId: 'usr_isolated_b',
                name: 'Owned by session',
                type: 'Cash',
                openingBalance: 20,
                currentBalance: 20,
                currency: 'USD',
              ),
            );
        expect(
          (await AccountRepository(
            testDb,
          ).getAccountById('acc_spoofed_owner'))?.userId,
          equals(testUser.id),
        );

        final foreignAccount = const Account(
          id: 'acc_foreign_owner',
          userId: 'usr_isolated_b',
          name: 'Private account',
          type: 'Cash',
          openingBalance: 30,
          currentBalance: 30,
          currency: 'USD',
        );
        final repository = AccountRepository(testDb);
        await repository.createAccount(foreignAccount);

        await expectLater(
          () => container
              .read(accountProvider.notifier)
              .updateAccountStatus(foreignAccount.id, 'closed'),
          throwsA(isA<AccountValidationException>()),
        );
        expect(
          (await repository.getAccountById(foreignAccount.id))?.status,
          equals('active'),
        );
        await expectLater(
          () => container
              .read(accountProvider.notifier)
              .adjustAccountBalance(
                accountId: foreignAccount.id,
                newBalance: 0,
                reason: 'must be isolated',
              ),
          throwsA(isA<AccountValidationException>()),
        );
        expect(
          await repository.getAccountAdjustments(foreignAccount.id),
          isEmpty,
        );
      },
    );

    Future<void> flushFfiAsync(
      WidgetTester tester, {
      Finder? untilFound,
    }) async {
      await tester.pump();
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
        if (untilFound != null && untilFound.evaluate().isNotEmpty) {
          break;
        }
      }
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets(
      'AccountsScreen renders loading, error+retry, empty state, filter chips, and Debit Card accounts',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // 1. Loading state
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('accounts_loading_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(testDb),
              sessionTokenStorageProvider.overrideWithValue(tokenStorage),
              authProvider.overrideWith(() => _FixedAuthNotifier(testUser)),
              settingsProvider.overrideWith(() => _FixedSettingsNotifier()),
              accountProvider.overrideWith(() => _LoadingAccountNotifier()),
            ],
            child: const MaterialApp(home: AccountsScreen()),
          ),
        );
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        // 2. Error state + Retry button
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('accounts_error_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(testDb),
              sessionTokenStorageProvider.overrideWithValue(tokenStorage),
              authProvider.overrideWith(() => _FixedAuthNotifier(testUser)),
              settingsProvider.overrideWith(() => _FixedSettingsNotifier()),
              accountProvider.overrideWith(() => _ErrorAccountNotifier()),
            ],
            child: const MaterialApp(home: AccountsScreen()),
          ),
        );
        await tester.pump();
        expect(find.text('Unable to load accounts'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);

        // 3. Empty state -> populated state with Debit Card + USD currency
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('accounts_data_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(testDb),
              sessionTokenStorageProvider.overrideWithValue(tokenStorage),
              authProvider.overrideWith(() => _FixedAuthNotifier(testUser)),
              settingsProvider.overrideWith(() => _FixedSettingsNotifier()),
            ],
            child: const MaterialApp(home: AccountsScreen()),
          ),
        );
        await flushFfiAsync(
          tester,
          untilFound: find.text('No accounts configured yet'),
        );
        expect(find.text('No accounts configured yet'), findsOneWidget);

        await tester.runAsync(() async {
          final repo = AccountRepository(testDb);
          await repo.createAccount(
            const Account(
              id: 'acc_ui_debit',
              userId: 'usr_demo_primary',
              name: 'Travel Debit Card',
              type: 'Debit Card',
              openingBalance: 1200.0,
              currentBalance: 1200.0,
              currency: 'USD',
            ),
          );
          await repo.createAccount(
            const Account(
              id: 'acc_ui_closed',
              userId: 'usr_demo_primary',
              name: 'Closed Old Vault',
              type: 'Savings Account',
              openingBalance: 500.0,
              currentBalance: 500.0,
              currency: 'INR',
              status: 'closed',
            ),
          );
        });

        final element = tester.element(find.byType(AccountsScreen));
        await tester.runAsync(
          () => ProviderScope.containerOf(
            element,
          ).read(accountProvider.notifier).loadAccounts(),
        );
        await flushFfiAsync(tester, untilFound: find.text('Travel Debit Card'));

        expect(find.text('Travel Debit Card'), findsOneWidget);
        expect(find.text('Debit Cards & Other Accounts'), findsOneWidget);
        expect(find.textContaining(r'$1,200.00'), findsWidgets);
        expect(find.text('Closed Old Vault'), findsOneWidget);

        // Filter by Active hides closed account
        await tester.tap(find.textContaining('Active ('));
        await tester.pump();
        expect(find.text('Travel Debit Card'), findsOneWidget);
        expect(find.text('Closed Old Vault'), findsNothing);
      },
    );

    testWidgets(
      'DeleteAccountDialog protects accounts with history and allows unreferenced delete',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const referencedAccount = Account(
          id: 'acc_dlg_ref',
          userId: 'usr_demo_primary',
          name: 'History Account',
          type: 'Bank Account',
          openingBalance: 1000.0,
          currentBalance: 1000.0,
          currency: 'USD',
        );
        const emptyAccount = Account(
          id: 'acc_dlg_empty',
          userId: 'usr_demo_primary',
          name: 'Empty Account',
          type: 'Cash',
          openingBalance: 0.0,
          currentBalance: 0.0,
          currency: 'INR',
        );

        await tester.runAsync(() async {
          final accountRepo = AccountRepository(testDb);
          final txRepo = TransactionRepository(testDb);
          final txNow = DateTime.now();

          await accountRepo.createAccount(referencedAccount);
          await txRepo.createTransaction(
            TransactionModel(
              id: 'tx_dlg_ref',
              sourceAccountId: referencedAccount.id,
              type: 'income',
              amount: 250.0,
              date: txNow,
              createdAt: txNow,
              updatedAt: txNow,
            ),
          );
          await accountRepo.createAccount(emptyAccount);
        });

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('delete_ref_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(testDb),
              sessionTokenStorageProvider.overrideWithValue(tokenStorage),
              authProvider.overrideWith(() => _FixedAuthNotifier(testUser)),
              settingsProvider.overrideWith(() => _FixedSettingsNotifier()),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: DeleteAccountDialog(account: referencedAccount),
              ),
            ),
          ),
        );
        await flushFfiAsync(
          tester,
          untilFound: find.text('Financial History Protected'),
        );

        expect(find.text('Financial History Protected'), findsOneWidget);
        expect(find.text('Archive Account (Closed)'), findsOneWidget);

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('delete_empty_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(testDb),
              sessionTokenStorageProvider.overrideWithValue(tokenStorage),
              authProvider.overrideWith(() => _FixedAuthNotifier(testUser)),
              settingsProvider.overrideWith(() => _FixedSettingsNotifier()),
            ],
            child: const MaterialApp(
              home: Scaffold(body: DeleteAccountDialog(account: emptyAccount)),
            ),
          ),
        );
        await flushFfiAsync(
          tester,
          untilFound: find.text('Confirm Account Deletion'),
        );

        expect(find.text('Confirm Account Deletion'), findsOneWidget);
        expect(
          find.widgetWithText(ElevatedButton, 'Delete Account'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'AccountFormDialog enforces validation and AccountDetailScreen displays account currency and reconciliation',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.runAsync(() async {
          final accountRepo = AccountRepository(testDb);
          const usdAcc = Account(
            id: 'acc_detail_ui',
            userId: 'usr_demo_primary',
            name: 'USD Brokerage',
            type: 'Investment Account',
            openingBalance: 2500.0,
            currentBalance: 2500.0,
            currency: 'USD',
          );
          await accountRepo.createAccount(usdAcc);
        });

        // 1. AccountFormDialog validation check
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('form_dialog_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(testDb),
              sessionTokenStorageProvider.overrideWithValue(tokenStorage),
              authProvider.overrideWith(() => _FixedAuthNotifier(testUser)),
              settingsProvider.overrideWith(() => _FixedSettingsNotifier()),
            ],
            child: const MaterialApp(home: Scaffold(body: AccountFormDialog())),
          ),
        );
        await flushFfiAsync(tester, untilFound: find.text('Create Account'));
        await tester.tap(find.text('Create Account'));
        await tester.pump();
        expect(find.text('Please enter account name'), findsOneWidget);

        // 2. AccountDetailScreen displays USD and Reconciled ledger badge
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('detail_screen_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(testDb),
              sessionTokenStorageProvider.overrideWithValue(tokenStorage),
              authProvider.overrideWith(() => _FixedAuthNotifier(testUser)),
              settingsProvider.overrideWith(() => _FixedSettingsNotifier()),
            ],
            child: const MaterialApp(
              home: AccountDetailScreen(accountId: 'acc_detail_ui'),
            ),
          ),
        );
        await flushFfiAsync(tester, untilFound: find.text('USD Brokerage'));
        expect(find.text('USD Brokerage'), findsWidgets);
        expect(find.textContaining(r'$2,500.00'), findsWidgets);
        expect(find.text('Reconciled'), findsOneWidget);
        // Let the offstage adjustment tab's account-scoped FutureBuilder finish
        // before tearDown closes the in-memory database.
        await flushFfiAsync(tester);
      },
    );
  });
}
