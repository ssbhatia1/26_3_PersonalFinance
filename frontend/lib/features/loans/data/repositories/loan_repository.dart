import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../models/loan.dart';
import '../models/loan_repayment.dart';
import '../../../transactions/data/models/transaction.dart';
import '../../../transactions/data/repositories/transaction_repository.dart';
import '../../../../core/sync/sync_outbox_repository.dart';
import '../../../../core/utils/currency_amount.dart';

class LoanRepository {
  final AppDatabase _dbManager;
  final TransactionRepository _txRepo;
  final SyncOutboxRepository _syncOutbox;
  final _uuid = const Uuid();

  LoanRepository([
    AppDatabase? dbManager,
    TransactionRepository? txRepo,
    SyncOutboxRepository? syncOutbox,
  ]) : _dbManager = dbManager ?? AppDatabase.instance,
       _txRepo = txRepo ?? TransactionRepository(dbManager),
       _syncOutbox = syncOutbox ?? const SyncOutboxRepository();

  Future<List<Loan>> getAllLoans({
    String? status,
    required String userId,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    final whereClauses = <String>[];
    final whereArgs = <dynamic>[];

    if (status != null) {
      whereClauses.add('l.status = ?');
      whereArgs.add(status);
    }

    if (userId == 'usr_demo_primary') {
      whereClauses.add('(a.user_id = ? OR a.user_id IS NULL)');
      whereArgs.add(userId);
    } else {
      whereClauses.add('a.user_id = ?');
      whereArgs.add(userId);
    }

    final where = whereClauses.isNotEmpty
        ? 'WHERE ${whereClauses.join(' AND ')}'
        : '';

    final query =
        '''
      SELECT 
        l.*,
        a.name AS account_name
      FROM ${DatabaseTables.loans} l
      INNER JOIN ${DatabaseTables.accounts} a ON l.account_id = a.id AND a.account_token IS NOT NULL AND a.account_token != ''
      $where
      ORDER BY l.start_date DESC
    ''';

    final rows = await db.rawQuery(
      query,
      whereArgs.isNotEmpty ? whereArgs : null,
    );
    return rows.map((r) => Loan.fromMap(r)).toList();
  }

  Future<void> createLoan(
    Loan loan, {
    required String userId,
    bool disburseToAccount = false,
  }) async {
    _validateUserId(userId);
    _validateLoan(loan);
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      final accountRows = await txn.query(
        DatabaseTables.accounts,
        columns: ['currency', 'user_id'],
        where: 'id = ?',
        whereArgs: [loan.accountId],
        limit: 1,
      );
      if (accountRows.isEmpty ||
          !_isOwnedBy(accountRows.single['user_id'] as String?, userId)) {
        throw StateError('Loan account not found for this user.');
      }
      final currency = accountRows.single['currency'] as String? ?? 'USD';
      final principalMinor = _toMinorUnits(loan.principal, currency);
      if (principalMinor <= 0) {
        throw ArgumentError('Principal is below the currency precision.');
      }
      final principal = _minorToMajor(principalMinor, currency);
      final loanValues = loan.toMap()
        ..['principal'] = principal
        ..['outstanding_balance'] = principal;
      await txn.insert(
        DatabaseTables.loans,
        loanValues,
        conflictAlgorithm: ConflictAlgorithm.fail,
      );
      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: userId,
        entityType: 'loan',
        entityId: loan.id,
        operation: 'create',
        payload: {
          'accountId': loan.accountId,
          'borrowerLenderName': loan.borrowerLenderName,
          'loanType': loan.loanType,
          'principalMinor': principalMinor,
          'outstandingMinor': principalMinor,
          'currencyCode': currency,
          'interestRate': loan.interestRate,
          'flexibleInterest': loan.isFlexibleInterest,
          'termMonths': loan.termMonths,
          'emiAmountMinor': CurrencyAmount.toMinorUnits(
            loan.emiAmount,
            currency,
          ),
          'startDate': loan.startDate.toIso8601String().substring(0, 10),
          'status': loan.status,
        },
      );

      if (!disburseToAccount) return;
      final now = DateTime.now();
      final income = loan.isBorrowed;
      final categoryId = await _resolveCategoryId(
        txn,
        income ? 'cat_inc_other' : 'cat_exp_other',
        income ? 'income' : 'expense',
      );
      await _txRepo.createTransactionInTransaction(
        txn,
        TransactionModel(
          id: _uuid.v4(),
          sourceAccountId: loan.accountId,
          type: income ? 'income' : 'expense',
          categoryId: categoryId,
          amount: principal,
          date: now,
          description: income
              ? 'Loan Disbursement: ${loan.borrowerLenderName}'
              : 'Money Lent: ${loan.borrowerLenderName}',
          payeePayer: loan.borrowerLenderName,
          paymentMethod: 'Bank Transfer',
          referenceNumber: 'loan-disbursement:${loan.id}',
          notes: income
              ? 'Loan disbursed to account'
              : 'Loan principal given to borrower',
          createdAt: now,
          updatedAt: now,
        ),
      );
    });
  }

  Future<void> updateLoan(Loan loan, {required String userId}) async {
    _validateUserId(userId);
    _validateLoan(loan);
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      final rows = await txn.rawQuery(
        '''
        SELECT l.*, a.user_id AS loan_owner, a.currency AS loan_currency
        FROM ${DatabaseTables.loans} l
        INNER JOIN ${DatabaseTables.accounts} a ON a.id = l.account_id
        WHERE l.id = ?
        LIMIT 1
        ''',
        [loan.id],
      );
      if (rows.isEmpty ||
          !_isOwnedBy(rows.single['loan_owner'] as String?, userId)) {
        throw StateError('Loan not found for this user.');
      }
      final previous = Loan.fromMap(rows.single);
      final loanCurrency = rows.single['loan_currency'] as String? ?? 'INR';
      if (previous.accountId != loan.accountId ||
          previous.loanType != loan.loanType ||
          previous.principal != loan.principal ||
          previous.outstandingBalance != loan.outstandingBalance) {
        throw StateError(
          'Account, loan type, principal, and outstanding balance are ledger-managed and cannot be edited.',
        );
      }
      if (loan.status == 'closed' && loan.outstandingBalance > 0) {
        throw StateError(
          'A loan cannot be closed while principal remains outstanding.',
        );
      }
      await txn.update(
        DatabaseTables.loans,
        {
          'borrower_lender_name': loan.borrowerLenderName.trim(),
          'interest_rate': loan.interestRate,
          'is_flexible_interest': loan.isFlexibleInterest ? 1 : 0,
          'term_months': loan.termMonths,
          'emi_amount': loan.emiAmount,
          'start_date': loan.startDate.toIso8601String(),
          'status': loan.status,
        },
        where: 'id = ?',
        whereArgs: [loan.id],
      );
      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: userId,
        entityType: 'loan',
        entityId: loan.id,
        operation: 'update',
        payload: {
          'accountId': loan.accountId,
          'borrowerLenderName': loan.borrowerLenderName,
          'loanType': loan.loanType,
          'principalMinor': CurrencyAmount.toMinorUnits(
            loan.principal,
            loanCurrency,
          ),
          'outstandingMinor': CurrencyAmount.toMinorUnits(
            loan.outstandingBalance,
            loanCurrency,
          ),
          'currencyCode': loanCurrency,
          'interestRate': loan.interestRate,
          'flexibleInterest': loan.isFlexibleInterest,
          'termMonths': loan.termMonths,
          'emiAmountMinor': CurrencyAmount.toMinorUnits(
            loan.emiAmount,
            loanCurrency,
          ),
          'startDate': loan.startDate.toIso8601String().substring(0, 10),
          'status': loan.status,
        },
      );
    });
  }

  Future<void> recordLoanRepayment({
    required Loan loan,
    required String userId,
    required double paymentAmount,
    required String paymentAccountId,
    double interestAmount = 0.0,
    String? note,
    String? idempotencyKey,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      if (!paymentAmount.isFinite ||
          !interestAmount.isFinite ||
          paymentAmount <= 0 ||
          interestAmount < 0) {
        throw ArgumentError(
          'Payment must be positive and interest cannot be negative.',
        );
      }
      final loanRows = await txn.rawQuery(
        '''
        SELECT l.*, a.currency AS loan_currency, a.user_id AS loan_owner
        FROM ${DatabaseTables.loans} l
        JOIN ${DatabaseTables.accounts} a ON a.id = l.account_id
        WHERE l.id = ?
      ''',
        [loan.id],
      );
      if (loanRows.isEmpty) throw StateError('Loan not found.');
      final persistedLoan = Loan.fromMap(loanRows.single);
      final loanOwner = loanRows.single['loan_owner'] as String?;
      if (!_isOwnedBy(loanOwner, userId)) {
        throw StateError('Loan not found for this user.');
      }
      final currency = (loanRows.single['loan_currency'] as String?) ?? 'USD';
      final accountRows = await txn.query(
        DatabaseTables.accounts,
        columns: ['currency', 'user_id'],
        where: 'id = ?',
        whereArgs: [paymentAccountId],
        limit: 1,
      );
      if (accountRows.isEmpty) throw StateError('Payment account not found.');
      final paymentAccount = accountRows.single;
      final paymentAccountOwner = paymentAccount['user_id'] as String?;
      if (paymentAccount['currency'] != currency ||
          !_isOwnedBy(paymentAccountOwner, userId)) {
        throw ArgumentError(
          'Payment account must belong to the same owner and use the loan currency.',
        );
      }

      final totalMinor = _toMinorUnits(paymentAmount, currency);
      final interestMinor = _toMinorUnits(interestAmount, currency);
      if (interestMinor > totalMinor) {
        throw ArgumentError('Interest cannot exceed the total payment.');
      }
      final principalMinor = totalMinor - interestMinor;

      final key = idempotencyKey ?? _uuid.v4();
      final existing = await txn.query(
        DatabaseTables.loanRepayments,
        where: 'idempotency_key = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final row = existing.single;
        final sameRequest =
            row['loan_id'] == loan.id &&
            row['account_id'] == paymentAccountId &&
            _toMinorUnits(
                  (row['payment_amount'] as num).toDouble(),
                  currency,
                ) ==
                totalMinor &&
            _toMinorUnits(
                  (row['principal_amount'] as num).toDouble(),
                  currency,
                ) ==
                principalMinor &&
            _toMinorUnits(
                  (row['interest_amount'] as num).toDouble(),
                  currency,
                ) ==
                interestMinor &&
            row['notes'] == note;
        if (!sameRequest) {
          throw StateError(
            'Repayment idempotency key was reused with different details.',
          );
        }
        return;
      }

      if (persistedLoan.status != 'active') {
        throw StateError('Closed loans cannot be repaid.');
      }
      final outstandingMinor = _toMinorUnits(
        persistedLoan.outstandingBalance,
        currency,
      );
      if (principalMinor > outstandingMinor) {
        throw StateError('Principal repayment exceeds outstanding principal.');
      }

      final principalValue = _minorToMajor(principalMinor, currency);
      final totalValue = _minorToMajor(totalMinor, currency);
      final interestValue = _minorToMajor(interestMinor, currency);
      final nextOutstandingMinor = outstandingMinor - principalMinor;
      final nextOutstanding = _minorToMajor(nextOutstandingMinor, currency);
      final now = DateTime.now();
      final transactionId = _uuid.v4();
      final income = persistedLoan.isLent;
      final categoryId = await _resolveCategoryId(
        txn,
        income ? 'cat_inc_other' : 'cat_exp_emi',
        income ? 'income' : 'expense',
      );
      await _txRepo.createTransactionInTransaction(
        txn,
        TransactionModel(
          id: transactionId,
          sourceAccountId: paymentAccountId,
          type: income ? 'income' : 'expense',
          categoryId: categoryId,
          amount: totalValue,
          date: now,
          description: income
              ? 'Loan Repayment Received: ${persistedLoan.borrowerLenderName}'
              : 'Loan Repayment: ${persistedLoan.borrowerLenderName}',
          payeePayer: persistedLoan.borrowerLenderName,
          paymentMethod: 'Bank Transfer',
          referenceNumber: 'loan-repayment:$key',
          notes:
              'Principal: $principalValue; interest: $interestValue${note == null ? '' : '; $note'}',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await txn.update(
        DatabaseTables.loans,
        {
          'outstanding_balance': nextOutstanding,
          'status': nextOutstandingMinor == 0 ? 'closed' : 'active',
        },
        where: 'id = ?',
        whereArgs: [loan.id],
      );
      final repaymentId = _uuid.v4();
      await txn.insert(DatabaseTables.loanRepayments, {
        'id': repaymentId,
        'loan_id': loan.id,
        'payment_amount': totalValue,
        'principal_amount': principalValue,
        'interest_amount': interestValue,
        'payment_date': now.toIso8601String(),
        'account_id': paymentAccountId,
        'transaction_id': transactionId,
        'idempotency_key': key,
        'notes': note,
        'created_at': now.toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.fail);
      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: userId,
        entityType: 'loan_repayment',
        entityId: repaymentId,
        operation: 'create',
        payload: {
          'loanId': loan.id,
          'idempotencyKey': key,
          'accountId': paymentAccountId,
          'principalMinor': principalMinor,
          'interestMinor': interestMinor,
          'paymentDate': now.toIso8601String().substring(0, 10),
          'notes': note,
        },
      );
    });
  }

  Future<List<LoanRepayment>> getLoanRepayments(
    String loanId, {
    required String userId,
  }) async {
    if (userId.trim().isEmpty) {
      throw ArgumentError('A user is required to load loan repayments.');
    }
    final db = await _dbManager.database;
    final ownerFilter = '''
      (loan_account.user_id = ? OR
        (loan_account.user_id IS NULL AND ? = 'usr_demo_primary'))
      AND
      (a.user_id = ? OR
        (a.user_id IS NULL AND ? = 'usr_demo_primary'))
    ''';
    final query =
        '''
      SELECT 
        lr.*,
        a.name AS account_name
      FROM ${DatabaseTables.loanRepayments} lr
      INNER JOIN ${DatabaseTables.loans} l ON lr.loan_id = l.id
      INNER JOIN ${DatabaseTables.accounts} loan_account ON l.account_id = loan_account.id
      LEFT JOIN ${DatabaseTables.accounts} a ON lr.account_id = a.id
      WHERE lr.loan_id = ? AND $ownerFilter
      ORDER BY lr.payment_date DESC, lr.created_at DESC
    ''';
    final rows = await db.rawQuery(query, [
      loanId,
      userId,
      userId,
      userId,
      userId,
    ]);
    return rows.map((r) => LoanRepayment.fromMap(r)).toList();
  }

  Future<String?> _resolveCategoryId(
    DatabaseExecutor executor,
    String preferredId,
    String type,
  ) async {
    final rows = await executor.query(
      DatabaseTables.categories,
      where: 'id = ?',
      whereArgs: [preferredId],
      limit: 1,
    );
    if (rows.isNotEmpty) return preferredId;
    final fallback = await executor.query(
      DatabaseTables.categories,
      where: 'type = ?',
      whereArgs: [type],
      limit: 1,
    );
    if (fallback.isNotEmpty) return fallback.first['id'] as String;
    return null;
  }

  Future<void> deleteLoan(String id, {required String userId}) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      final loanRows = await txn.rawQuery(
        '''
        SELECT a.user_id AS loan_owner
        FROM ${DatabaseTables.loans} l
        INNER JOIN ${DatabaseTables.accounts} a ON a.id = l.account_id
        WHERE l.id = ?
        LIMIT 1
        ''',
        [id],
      );
      if (loanRows.isEmpty ||
          !_isOwnedBy(loanRows.single['loan_owner'] as String?, userId)) {
        throw StateError('Loan not found for this user.');
      }
      final history = await txn.query(
        DatabaseTables.loanRepayments,
        columns: ['id'],
        where: 'loan_id = ?',
        whereArgs: [id],
        limit: 1,
      );
      final disbursement = await txn.query(
        DatabaseTables.transactions,
        columns: ['id'],
        where: 'reference_number = ?',
        whereArgs: ['loan-disbursement:$id'],
        limit: 1,
      );
      if (history.isNotEmpty || disbursement.isNotEmpty) {
        throw StateError('A loan with financial history cannot be deleted.');
      }
      await txn.delete(DatabaseTables.loans, where: 'id = ?', whereArgs: [id]);
      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: userId,
        entityType: 'loan',
        entityId: id,
        operation: 'delete',
        payload: {'id': id},
      );
    });
  }

  void _validateUserId(String userId) {
    if (userId.trim().isEmpty) {
      throw ArgumentError('A signed-in user is required for loan operations.');
    }
  }

  bool _isOwnedBy(String? accountOwnerId, String userId) =>
      accountOwnerId == userId ||
      (userId == 'usr_demo_primary' && accountOwnerId == null);

  int _minorDigits(String currency) {
    const zeroDigits = {'JPY', 'KRW', 'VND'};
    const threeDigits = {'BHD', 'JOD', 'KWD', 'OMR', 'TND'};
    if (zeroDigits.contains(currency)) return 0;
    if (threeDigits.contains(currency)) return 3;
    return 2;
  }

  int _toMinorUnits(double amount, String currency) {
    if (!amount.isFinite) throw ArgumentError('Amount must be finite.');
    final digits = _minorDigits(currency);
    final factor = digits == 0
        ? 1
        : digits == 3
        ? 1000
        : 100;
    return (amount * factor).round();
  }

  double _minorToMajor(int amount, String currency) {
    final digits = _minorDigits(currency);
    final factor = digits == 0
        ? 1
        : digits == 3
        ? 1000
        : 100;
    return amount / factor;
  }

  void _validateLoan(Loan loan) {
    if (loan.borrowerLenderName.trim().isEmpty ||
        loan.borrowerLenderName.trim().length > 200) {
      throw ArgumentError(
        'Borrower or lender name must contain 1 to 200 characters.',
      );
    }
    if (loan.loanType != 'borrowed' && loan.loanType != 'lent') {
      throw ArgumentError('Loan type must be borrowed or lent.');
    }
    if (!loan.principal.isFinite ||
        loan.principal <= 0 ||
        !loan.interestRate.isFinite ||
        loan.interestRate < 0 ||
        loan.interestRate > 999.999999 ||
        loan.termMonths <= 0 ||
        !loan.emiAmount.isFinite ||
        loan.emiAmount < 0) {
      throw ArgumentError(
        'Loan principal, interest rate, tenure, or EMI is invalid.',
      );
    }
    if (loan.status != 'active' && loan.status != 'closed') {
      throw ArgumentError('Loan status must be active or closed.');
    }
    if (loan.status == 'closed' && loan.outstandingBalance > 0) {
      throw ArgumentError(
        'A loan with outstanding principal cannot be closed.',
      );
    }
    try {
      final maturityDate = loan.maturityDate;
      if (maturityDate.isBefore(loan.startDate)) {
        throw ArgumentError(
          'Loan maturity date is outside the supported range.',
        );
      }
    } on RangeError {
      throw ArgumentError('Loan maturity date is outside the supported range.');
    }
  }
}
