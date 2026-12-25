import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/features/accounts/data/models/account.dart';
import 'package:personal_finance/features/accounts/data/repositories/account_repository.dart';
import 'package:personal_finance/features/accounts/presentation/providers/account_provider.dart';
import 'package:personal_finance/features/authentication/data/models/user.dart';
import 'package:personal_finance/features/authentication/presentation/providers/auth_provider.dart';
import 'package:personal_finance/features/financial_calendar/presentation/providers/financial_calendar_provider.dart';
import 'package:personal_finance/features/loans/presentation/providers/loan_provider.dart';
import 'package:personal_finance/features/recurring_transactions/presentation/providers/recurring_provider.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';
import 'package:personal_finance/features/transactions/data/repositories/transaction_repository.dart';
import 'package:personal_finance/features/transactions/presentation/providers/transaction_provider.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
    'calendar provider stays local and filters transactions by owner',
    () async {
      final database = AppDatabase.inMemory();
      await database.ensureTablesAndDemoUser();
      final accountRepository = AccountRepository(database);
      final transactionRepository = TransactionRepository(database);
      const ownerId = 'usr_demo_primary';
      const otherOwnerId = 'calendar_other_user';
      final now = DateTime(2026, 1, 1);
      final db = await database.database;
      await db.insert('users', {
        'id': otherOwnerId,
        'email': 'calendar-other@example.test',
        'username': 'calendar_other',
        'full_name': 'Other User',
        'password_hash': 'test-hash',
        'salt': 'test-salt',
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      });

      await accountRepository.createAccount(
        const Account(
          id: 'calendar-owner-account',
          userId: ownerId,
          accountToken: 'calendar-owner-token',
          name: 'Owner account',
          type: 'checking',
          openingBalance: 0,
          currentBalance: 0,
          currency: 'USD',
        ),
      );
      await accountRepository.createAccount(
        const Account(
          id: 'calendar-other-account',
          userId: otherOwnerId,
          accountToken: 'calendar-other-token',
          name: 'Other account',
          type: 'checking',
          openingBalance: 0,
          currentBalance: 0,
          currency: 'EUR',
        ),
      );
      await transactionRepository.createTransaction(
        _transaction('owner-event', 'calendar-owner-account', now),
      );
      await transactionRepository.createTransaction(
        _transaction('other-event', 'calendar-other-account', now),
      );

      final owner = User(
        id: ownerId,
        email: 'owner@example.test',
        username: 'owner',
        fullName: 'Owner',
        passwordHash: 'test-hash',
        salt: 'test-salt',
        createdAt: now,
        updatedAt: now,
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          authProvider.overrideWith(() => _FixedAuthNotifier(owner)),
          accountProvider.overrideWith(_FixedAccountNotifier.new),
          loanProvider.overrideWith(_FixedLoanNotifier.new),
          allTransactionsProvider.overrideWith(
            (ref) => transactionRepository.getTransactions(userId: ownerId),
          ),
          paymentRecordsProvider.overrideWith((ref, status) async => []),
        ],
      );
      try {
        final events = await container.read(
          financialCalendarEventsProvider.future,
        );
        expect(events.map((event) => event.id), ['transaction:owner-event']);
        expect(events.single.currency, 'USD');
      } finally {
        container.dispose();
        await database.close();
      }
    },
  );

  test(
    'calendar provider returns an empty local result without a user',
    () async {
      final container = ProviderContainer(
        overrides: [authProvider.overrideWith(() => _FixedAuthNotifier(null))],
      );
      addTearDown(container.dispose);

      expect(
        await container.read(financialCalendarEventsProvider.future),
        isEmpty,
      );
    },
  );
}

TransactionModel _transaction(String id, String accountId, DateTime date) =>
    TransactionModel(
      id: id,
      sourceAccountId: accountId,
      type: 'expense',
      amount: 10,
      date: date,
      createdAt: date,
      updatedAt: date,
    );

class _FixedAuthNotifier extends AuthNotifier {
  _FixedAuthNotifier(this._user);

  final User? _user;

  @override
  AuthState build() => AuthState(user: _user);
}

class _FixedAccountNotifier extends AccountNotifier {
  @override
  AccountState build() => const AccountState();
}

class _FixedLoanNotifier extends LoanNotifier {
  @override
  LoanState build() => const LoanState();
}
