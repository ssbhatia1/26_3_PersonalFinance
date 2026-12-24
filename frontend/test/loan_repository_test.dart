import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/features/accounts/data/models/account.dart';
import 'package:personal_finance/features/accounts/data/repositories/account_repository.dart';
import 'package:personal_finance/features/loans/data/models/loan.dart';
import 'package:personal_finance/features/loans/data/repositories/loan_repository.dart';
import 'package:personal_finance/features/loans/presentation/providers/loan_provider.dart';
import 'package:personal_finance/features/transactions/data/repositories/transaction_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late AppDatabase database;
  late AccountRepository accounts;
  late LoanRepository loans;

  setUp(() async {
    database = AppDatabase.inMemory(seedData: false);
    await database.ensureTablesAndDemoUser();
    accounts = AccountRepository(database);
    loans = LoanRepository(database, TransactionRepository(database));
    await accounts.createAccount(
      const Account(
        id: 'loan-test-account',
        userId: 'usr_demo_primary',
        accountToken: 'loan-test-account-token',
        name: 'Loan Test Account',
        type: 'checking',
        openingBalance: 1000,
        currentBalance: 1000,
        currency: 'INR',
      ),
    );
  });

  tearDown(() async => database.close());

  Loan loan({
    String id = 'loan-test-1',
    String type = 'borrowed',
    String accountId = 'loan-test-account',
  }) => Loan(
    id: id,
    accountId: accountId,
    borrowerLenderName: 'Test Counterparty',
    loanType: type,
    principal: 500,
    outstandingBalance: 500,
    startDate: DateTime(2026, 1, 1),
    termMonths: 12,
  );

  test('outstanding debt summaries stay separate by account currency', () {
    Loan summaryLoan({
      required String id,
      required String accountId,
      required String type,
      required double balance,
      String status = 'active',
    }) => Loan(
      id: id,
      accountId: accountId,
      borrowerLenderName: id,
      loanType: type,
      principal: balance,
      outstandingBalance: balance,
      startDate: DateTime(2026, 1, 1),
      status: status,
    );

    final state = LoanState(
      loans: [
        summaryLoan(
          id: 'usd-a',
          accountId: 'account-usd',
          type: 'borrowed',
          balance: 120.25,
        ),
        summaryLoan(
          id: 'usd-b',
          accountId: 'account-usd',
          type: 'borrowed',
          balance: 10,
        ),
        summaryLoan(
          id: 'eur',
          accountId: 'account-eur',
          type: 'borrowed',
          balance: 80.50,
        ),
        summaryLoan(
          id: 'fallback',
          accountId: 'missing-account',
          type: 'borrowed',
          balance: 7,
        ),
        summaryLoan(
          id: 'closed',
          accountId: 'account-usd',
          type: 'borrowed',
          balance: 500,
          status: 'closed',
        ),
        summaryLoan(
          id: 'lent',
          accountId: 'account-usd',
          type: 'lent',
          balance: 200,
        ),
      ],
    );

    expect(
      state.outstandingByCurrency(
        loanType: 'borrowed',
        accountCurrencies: {'account-usd': 'USD', 'account-eur': 'EUR'},
        fallbackCurrency: 'INR',
      ),
      {'USD': 130.25, 'EUR': 80.5, 'INR': 7.0},
    );
  });

  test(
    'loan disbursement and loan row commit together with correct balance sign',
    () async {
      await loans.createLoan(
        loan(),
        userId: 'usr_demo_primary',
        disburseToAccount: true,
      );
      expect(
        (await accounts.getAccountById('loan-test-account'))!.currentBalance,
        1500,
      );
      expect(
        (await loans.getAllLoans(userId: 'usr_demo_primary')),
        hasLength(1),
      );
      final db = await database.database;
      expect(
        await db.query(
          'transactions',
          where: 'reference_number = ?',
          whereArgs: ['loan-disbursement:loan-test-1'],
        ),
        hasLength(1),
      );

      await loans.createLoan(
        loan(id: 'loan-test-2', type: 'lent'),
        userId: 'usr_demo_primary',
        disburseToAccount: true,
      );
      expect(
        (await accounts.getAccountById('loan-test-account'))!.currentBalance,
        1000,
      );
    },
  );

  test(
    'repayment stores principal and interest and applies one atomic ledger transaction',
    () async {
      final borrowed = loan();
      await loans.createLoan(borrowed, userId: 'usr_demo_primary');
      await loans.recordLoanRepayment(
        loan: borrowed,
        userId: 'usr_demo_primary',
        paymentAmount: 110.00,
        paymentAccountId: 'loan-test-account',
        interestAmount: 10.00,
        note: 'Installment',
        idempotencyKey: 'repayment-request-1',
      );

      expect(
        (await accounts.getAccountById('loan-test-account'))!.currentBalance,
        890,
      );
      final db = await database.database;
      final savedLoan = await db.query(
        'loans',
        where: 'id = ?',
        whereArgs: [borrowed.id],
      );
      expect(savedLoan.single['outstanding_balance'], 400);
      final repayments = await loans.getLoanRepayments(
        borrowed.id,
        userId: 'usr_demo_primary',
      );
      expect(repayments, hasLength(1));
      expect(repayments.single.paymentAmount, 110);
      expect(repayments.single.principalAmount, 100);
      expect(repayments.single.interestAmount, 10);
      final txRows = await db.query(
        'transactions',
        where: 'reference_number = ?',
        whereArgs: ['loan-repayment:repayment-request-1'],
      );
      expect(txRows, hasLength(1));
      expect(txRows.single['amount'], 110);

      // A retry with the same request key has no second balance or history effect.
      await loans.recordLoanRepayment(
        loan: borrowed,
        userId: 'usr_demo_primary',
        paymentAmount: 110,
        paymentAccountId: 'loan-test-account',
        interestAmount: 10,
        note: 'Installment',
        idempotencyKey: 'repayment-request-1',
      );
      expect(
        (await accounts.getAccountById('loan-test-account'))!.currentBalance,
        890,
      );
      await loans.recordLoanRepayment(
        loan: borrowed,
        userId: 'usr_demo_primary',
        paymentAmount: 400,
        paymentAccountId: 'loan-test-account',
        idempotencyKey: 'repayment-request-final',
      );
      expect(
        (await accounts.getAccountById('loan-test-account'))!.currentBalance,
        490,
      );
      final closedLoan = await db.query(
        'loans',
        where: 'id = ?',
        whereArgs: [borrowed.id],
      );
      expect(closedLoan.single['status'], 'closed');
      await loans.recordLoanRepayment(
        loan: borrowed,
        userId: 'usr_demo_primary',
        paymentAmount: 400,
        paymentAccountId: 'loan-test-account',
        idempotencyKey: 'repayment-request-final',
      );
      expect(
        (await accounts.getAccountById('loan-test-account'))!.currentBalance,
        490,
      );
      expect(
        await loans.getLoanRepayments(borrowed.id, userId: 'usr_demo_primary'),
        hasLength(2),
      );
    },
  );

  test(
    'lent-loan repayment increases the selected account and duplicate keys reject changed data',
    () async {
      final lent = loan(type: 'lent');
      await loans.createLoan(lent, userId: 'usr_demo_primary');
      await loans.recordLoanRepayment(
        loan: lent,
        userId: 'usr_demo_primary',
        paymentAmount: 75,
        paymentAccountId: 'loan-test-account',
        interestAmount: 5,
        idempotencyKey: 'lent-repayment-1',
      );
      expect(
        (await accounts.getAccountById('loan-test-account'))!.currentBalance,
        1075,
      );
      await expectLater(
        loans.recordLoanRepayment(
          loan: lent,
          userId: 'usr_demo_primary',
          paymentAmount: 76,
          paymentAccountId: 'loan-test-account',
          interestAmount: 5,
          idempotencyKey: 'lent-repayment-1',
        ),
        throwsStateError,
      );
      expect(
        (await accounts.getAccountById('loan-test-account'))!.currentBalance,
        1075,
      );
      expect(
        await loans.getLoanRepayments(lent.id, userId: 'usr_demo_primary'),
        hasLength(1),
      );
    },
  );

  test('repayment history is limited to the loan owner', () async {
    final db = await database.database;
    final now = DateTime.now().toIso8601String();
    await db.insert('users', {
      'id': 'other-loan-owner',
      'email': 'other-loan-owner@example.test',
      'username': 'other-loan-owner',
      'full_name': 'Other Owner',
      'password_hash': 'test-hash',
      'salt': 'test-salt',
      'created_at': now,
      'updated_at': now,
    });
    await accounts.createAccount(
      const Account(
        id: 'other-loan-account',
        userId: 'other-loan-owner',
        accountToken: 'other-loan-account-token',
        name: 'Other Owner Account',
        type: 'checking',
        openingBalance: 1000,
        currentBalance: 1000,
        currency: 'INR',
      ),
    );

    final foreignLoan = loan(
      id: 'other-owner-loan',
      accountId: 'other-loan-account',
    );
    await loans.createLoan(foreignLoan, userId: 'other-loan-owner');
    await loans.recordLoanRepayment(
      loan: foreignLoan,
      userId: 'other-loan-owner',
      paymentAmount: 50,
      paymentAccountId: 'other-loan-account',
      idempotencyKey: 'other-owner-repayment',
    );

    expect(
      await loans.getLoanRepayments(foreignLoan.id, userId: 'usr_demo_primary'),
      isEmpty,
    );
    expect(
      await loans.getLoanRepayments(foreignLoan.id, userId: 'other-loan-owner'),
      hasLength(1),
    );
    await expectLater(
      loans.updateLoan(
        foreignLoan.copyWith(borrowerLenderName: 'Unauthorized edit'),
        userId: 'usr_demo_primary',
      ),
      throwsStateError,
    );
    await expectLater(
      loans.recordLoanRepayment(
        loan: foreignLoan,
        userId: 'usr_demo_primary',
        paymentAmount: 25,
        paymentAccountId: 'other-loan-account',
      ),
      throwsStateError,
    );
    await expectLater(
      loans.deleteLoan(foreignLoan.id, userId: 'usr_demo_primary'),
      throwsStateError,
    );
    expect(await loans.getAllLoans(userId: 'other-loan-owner'), hasLength(1));
  });

  test(
    'overpayment rolls back and loans with ledger history cannot be deleted',
    () async {
      final borrowed = loan();
      await loans.createLoan(
        borrowed,
        userId: 'usr_demo_primary',
        disburseToAccount: true,
      );
      await expectLater(
        loans.recordLoanRepayment(
          loan: borrowed,
          userId: 'usr_demo_primary',
          paymentAmount: 600,
          paymentAccountId: 'loan-test-account',
        ),
        throwsStateError,
      );
      expect(
        (await accounts.getAccountById('loan-test-account'))!.currentBalance,
        1500,
      );
      expect(
        await loans.getLoanRepayments(borrowed.id, userId: 'usr_demo_primary'),
        isEmpty,
      );
      await expectLater(
        loans.deleteLoan(borrowed.id, userId: 'usr_demo_primary'),
        throwsStateError,
      );
      expect(await loans.getAllLoans(userId: 'usr_demo_primary'), hasLength(1));
    },
  );
}
