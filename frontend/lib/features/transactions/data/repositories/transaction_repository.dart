import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../../core/sync/sync_outbox_repository.dart';
import '../../../../core/utils/currency_amount.dart';
import '../../../financial_goals/data/models/financial_goal.dart';
import '../models/transaction.dart';

class TransactionRepository {
  final AppDatabase _dbManager;
  final SyncOutboxRepository _syncOutbox;
  final _uuid = const Uuid();

  TransactionRepository([
    AppDatabase? dbManager,
    SyncOutboxRepository? syncOutboxRepository,
  ]) : _dbManager = dbManager ?? AppDatabase.instance,
       _syncOutbox = syncOutboxRepository ?? const SyncOutboxRepository();

  /// Insert a new transaction with atomic balance updates and audit logging
  Future<TransactionModel> createTransaction(TransactionModel tx) async {
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      await createTransactionInTransaction(txn, tx);
    });

    return tx;
  }

  /// Creates a transaction in a caller-owned SQLite transaction. This lets a
  /// loan, its repayment row, and the account balance effect commit atomically.
  Future<void> createTransactionInTransaction(
    DatabaseExecutor txn,
    TransactionModel tx,
  ) async {
    _validateTransaction(tx);
    final currencyCode = await _validateAccountsActive(txn, tx);
    await _validateCategoryExists(txn, tx.categoryId, tx.type);
    _validateCurrencyPrecision(tx, currencyCode);
    await _applyBalanceDelta(txn, tx, isReversal: false);
    final txMap = {
      ...tx.toMap(),
      'amount_minor': CurrencyAmount.toMinorUnits(tx.amount, currencyCode),
    };
    await txn.insert(
      DatabaseTables.transactions,
      txMap,
      conflictAlgorithm: ConflictAlgorithm.fail,
    );
    await txn.insert(DatabaseTables.auditLogs, {
      'id': _uuid.v4(),
      'entity_type': 'TRANSACTION',
      'entity_id': tx.id,
      'action': 'CREATE',
      'previous_value_json': null,
      'new_value_json': jsonEncode(tx.toMap()),
      'timestamp': DateTime.now().toIso8601String(),
    });
    await _enqueueTransactionMutation(txn, tx, operation: 'create');
  }

  /// Update an existing transaction with atomic reversal and re-application of balances
  Future<void> updateTransaction(TransactionModel updatedTx) async {
    _validateTransaction(updatedTx);

    final db = await _dbManager.database;
    await db.transaction((txn) async {
      await updateTransactionInTransaction(txn, updatedTx);
    });
  }

  /// Updates a transaction within a caller-owned SQLite transaction.
  Future<void> updateTransactionInTransaction(
    DatabaseExecutor txn,
    TransactionModel updatedTx,
  ) async {
    _validateTransaction(updatedTx);

    // 1. Fetch existing active transaction
    final existingMaps = await txn.query(
      DatabaseTables.transactions,
      where: 'id = ? AND is_deleted = 0',
      whereArgs: [updatedTx.id],
      limit: 1,
    );

    if (existingMaps.isEmpty) {
      throw StateError('Transaction with id ${updatedTx.id} not found.');
    }

    final oldTx = TransactionModel.fromMap(existingMaps.first);
    final currencyCode = await _validateAccountsActive(txn, updatedTx);
    await _validateCategoryExists(txn, updatedTx.categoryId, updatedTx.type);
    _validateCurrencyPrecision(updatedTx, currencyCode);

    // 2. Reverse previous balance effects
    await _applyBalanceDelta(txn, oldTx, isReversal: true);

    // 3. Apply new balance effects
    await _applyBalanceDelta(txn, updatedTx, isReversal: false);

    // 4. Update transaction row
    await txn.update(
      DatabaseTables.transactions,
      {
        ...updatedTx.toMap(),
        'amount_minor': CurrencyAmount.toMinorUnits(
          updatedTx.amount,
          currencyCode,
        ),
      },
      where: 'id = ?',
      whereArgs: [updatedTx.id],
    );

    // 5. Record Audit Log
    await txn.insert(DatabaseTables.auditLogs, {
      'id': _uuid.v4(),
      'entity_type': 'TRANSACTION',
      'entity_id': updatedTx.id,
      'action': 'UPDATE',
      'previous_value_json': jsonEncode(oldTx.toMap()),
      'new_value_json': jsonEncode(updatedTx.toMap()),
      'timestamp': DateTime.now().toIso8601String(),
    });

    await _enqueueTransactionMutation(txn, updatedTx, operation: 'update');
  }

  /// Soft-delete a transaction and reverse its balance effect atomically
  Future<void> deleteTransaction(String transactionId) async {
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      await deleteTransactionInTransaction(txn, transactionId);
    });
  }

  /// Soft-deletes a transaction within a caller-owned SQLite transaction.
  Future<void> deleteTransactionInTransaction(
    DatabaseExecutor txn,
    String transactionId,
  ) async {
    final existingMaps = await txn.query(
      DatabaseTables.transactions,
      where: 'id = ? AND is_deleted = 0',
      whereArgs: [transactionId],
      limit: 1,
    );

    if (existingMaps.isEmpty) return;
    final tx = TransactionModel.fromMap(existingMaps.first);

    // 1. Reverse balance effects
    await _applyBalanceDelta(txn, tx, isReversal: true);

    // 2. Mark soft deleted
    await txn.update(
      DatabaseTables.transactions,
      {'is_deleted': 1, 'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [transactionId],
    );

    // 3. Audit log
    await txn.insert(DatabaseTables.auditLogs, {
      'id': _uuid.v4(),
      'entity_type': 'TRANSACTION',
      'entity_id': transactionId,
      'action': 'DELETE',
      'previous_value_json': jsonEncode(tx.toMap()),
      'new_value_json': null,
      'timestamp': DateTime.now().toIso8601String(),
    });

    await _enqueueTransactionMutation(txn, tx, operation: 'delete');
  }

  Future<void> _enqueueTransactionMutation(
    DatabaseExecutor txn,
    TransactionModel tx, {
    required String operation,
  }) async {
    final sourceAccounts = await txn.query(
      DatabaseTables.accounts,
      columns: ['user_id', 'currency'],
      where: 'id = ?',
      whereArgs: [tx.sourceAccountId],
      limit: 1,
    );
    if (sourceAccounts.isEmpty) return;

    final ownerId = sourceAccounts.single['user_id'] as String?;
    if (ownerId == null || ownerId.isEmpty) return;

    if (tx.destinationAccountId != null) {
      final destinationAccounts = await txn.query(
        DatabaseTables.accounts,
        columns: ['user_id'],
        where: 'id = ?',
        whereArgs: [tx.destinationAccountId],
        limit: 1,
      );
      if (destinationAccounts.isEmpty ||
          destinationAccounts.single['user_id'] != ownerId) {
        return;
      }
    }

    final payload = operation == 'delete'
        ? {'id': tx.id}
        : {
            'id': tx.id,
            'type': tx.type,
            'sourceAccountId': tx.sourceAccountId,
            'destinationAccountId': tx.destinationAccountId,
            'categoryId': tx.categoryId,
            'amountDecimal': tx.amount.toStringAsFixed(
              CurrencyAmount.decimalDigits(
                sourceAccounts.single['currency'] as String,
              ),
            ),
            'amountMinor': CurrencyAmount.toMinorUnits(
              tx.amount,
              sourceAccounts.single['currency'] as String,
            ),
            'currencyCode': sourceAccounts.single['currency'] as String,
            'localDate': SyncOutboxRepository.localDate(tx.date),
            'timezoneId': 'UTC',
            'description': tx.description,
            'status': tx.status,
            'payeePayer': tx.payeePayer,
            'paymentMethod': tx.paymentMethod,
            'referenceNumber': tx.referenceNumber,
            'notes': tx.notes,
          };

    await _syncOutbox.enqueueLinkedMutation(
      transaction: txn,
      localOwnerId: ownerId,
      entityType: 'transaction',
      entityId: tx.id,
      operation: operation,
      payload: payload,
    );
  }

  /// Helper to adjust account balances mathematically
  Future<void> _applyBalanceDelta(
    DatabaseExecutor txn,
    TransactionModel tx, {
    required bool isReversal,
  }) async {
    if (tx.status.toLowerCase() != 'completed') return;
    final sourceRows = await txn.query(
      DatabaseTables.accounts,
      columns: ['currency'],
      where: 'id = ?',
      whereArgs: [tx.sourceAccountId],
      limit: 1,
    );
    if (sourceRows.isEmpty) {
      throw StateError(
        'Referenced source account ${tx.sourceAccountId} does not exist.',
      );
    }
    final sourceCurrency = sourceRows.single['currency'] as String;
    final baseMinor = CurrencyAmount.toMinorUnits(tx.amount, sourceCurrency);
    final sourceMinor = isReversal ? -baseMinor : baseMinor;

    if (tx.isIncome || tx.isRefund || tx.isAdjustment) {
      await CurrencyAmount.applySqliteBalanceDelta(
        txn,
        accountId: tx.sourceAccountId,
        currencyCode: sourceCurrency,
        deltaMinor: sourceMinor,
      );
    } else if (tx.isExpense || tx.isReversal) {
      await CurrencyAmount.applySqliteBalanceDelta(
        txn,
        accountId: tx.sourceAccountId,
        currencyCode: sourceCurrency,
        deltaMinor: -sourceMinor,
      );
    } else if (tx.isTransfer) {
      if (tx.destinationAccountId == null) {
        throw ArgumentError('Transfer destination account cannot be null');
      }
      final destinationRows = await txn.query(
        DatabaseTables.accounts,
        columns: ['currency'],
        where: 'id = ?',
        whereArgs: [tx.destinationAccountId],
        limit: 1,
      );
      if (destinationRows.isEmpty) {
        throw StateError(
          'Referenced destination account ${tx.destinationAccountId} does not exist.',
        );
      }
      final destinationCurrency = destinationRows.single['currency'] as String;
      if (destinationCurrency != sourceCurrency) {
        throw StateError(
          'Transfers between accounts with different currencies are not supported.',
        );
      }
      await CurrencyAmount.applySqliteBalanceDelta(
        txn,
        accountId: tx.sourceAccountId,
        currencyCode: sourceCurrency,
        deltaMinor: -sourceMinor,
      );
      await CurrencyAmount.applySqliteBalanceDelta(
        txn,
        accountId: tx.destinationAccountId!,
        currencyCode: destinationCurrency,
        deltaMinor: sourceMinor,
      );
    }

    // Sync financial goals linked to source or destination accounts
    await _syncLinkedGoals(txn, tx.sourceAccountId);
    if (tx.destinationAccountId != null) {
      await _syncLinkedGoals(txn, tx.destinationAccountId);
    }
  }

  Future<void> _syncLinkedGoals(DatabaseExecutor txn, String? accountId) async {
    if (accountId == null || accountId.isEmpty) return;

    final goalMaps = await txn.query(
      DatabaseTables.financialGoals,
      where: 'linked_account_id = ?',
      whereArgs: [accountId],
    );
    if (goalMaps.isEmpty) return;

    final accMaps = await txn.query(
      DatabaseTables.accounts,
      columns: ['current_balance'],
      where: 'id = ?',
      whereArgs: [accountId],
      limit: 1,
    );
    if (accMaps.isEmpty) return;

    final balance =
        (accMaps.first['current_balance'] as num?)?.toDouble() ?? 0.0;
    final newCurrent = balance < 0 ? 0.0 : balance;

    for (final map in goalMaps) {
      final goal = FinancialGoal.fromMap(map);
      final isDone = newCurrent >= goal.targetAmount;
      await txn.update(
        DatabaseTables.financialGoals,
        {'current_amount': newCurrent, 'is_completed': isDone ? 1 : 0},
        where: 'id = ?',
        whereArgs: [goal.id],
      );
    }
  }

  static const Set<String> allowedTypes = {
    'income',
    'expense',
    'transfer',
    'refund',
    'reversal',
    'adjustment',
  };

  static const Set<String> allowedStatuses = {
    'completed',
    'pending',
    'failed',
    'cancelled',
    'reversed',
  };

  void _validateTransaction(TransactionModel tx) {
    final normalizedType = tx.type.trim().toLowerCase();
    if (!allowedTypes.contains(normalizedType)) {
      throw ArgumentError('Unsupported transaction type: ${tx.type}');
    }
    final normalizedStatus = tx.status.trim().toLowerCase();
    if (!allowedStatuses.contains(normalizedStatus)) {
      throw ArgumentError('Unsupported transaction status: ${tx.status}');
    }
    if (tx.amount <= 0 || !tx.amount.isFinite) {
      throw ArgumentError('Transaction amount must be greater than zero.');
    }
    if (tx.isTransfer) {
      if (tx.destinationAccountId == null || tx.destinationAccountId!.isEmpty) {
        throw ArgumentError('Destination account is required for transfers.');
      }
      if (tx.sourceAccountId == tx.destinationAccountId) {
        throw ArgumentError(
          'Source and destination accounts cannot be the same.',
        );
      }
    } else if (tx.destinationAccountId != null &&
        tx.destinationAccountId!.isNotEmpty) {
      throw ArgumentError('Only transfers may have a destination account.');
    }
  }

  Future<void> _validateCategoryExists(
    DatabaseExecutor txn,
    String? categoryId,
    String transactionType,
  ) async {
    if (categoryId == null || categoryId.trim().isEmpty) return;
    final rows = await txn.query(
      DatabaseTables.categories,
      columns: ['id', 'type'],
      where: 'id = ?',
      whereArgs: [categoryId.trim()],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('Referenced category "$categoryId" does not exist.');
    }
    final categoryType = (rows.first['type'] as String?)?.trim().toLowerCase();
    final normalizedTxType = transactionType.trim().toLowerCase();
    if (normalizedTxType == 'income' &&
        categoryType != null &&
        categoryType != 'income' &&
        categoryType != 'both') {
      throw ArgumentError(
        'Income transactions must use an income category (got "$categoryType").',
      );
    }
    if (normalizedTxType == 'expense' &&
        categoryType != null &&
        categoryType != 'expense' &&
        categoryType != 'both') {
      throw ArgumentError(
        'Expense transactions must use an expense category (got "$categoryType").',
      );
    }
  }

  void _validateCurrencyPrecision(TransactionModel tx, String currencyCode) {
    if (!CurrencyAmount.isRepresentableMajorUnits(tx.amount, currencyCode)) {
      final digits = CurrencyAmount.decimalDigits(currencyCode);
      throw ArgumentError(
        'Transaction amount must use no more than $digits decimal places for $currencyCode.',
      );
    }
  }

  Future<String> _validateAccountsActive(
    DatabaseExecutor txn,
    TransactionModel tx,
  ) async {
    final accountIds = [
      tx.sourceAccountId,
      if (tx.destinationAccountId != null &&
          tx.destinationAccountId!.isNotEmpty)
        tx.destinationAccountId!,
    ];
    final accountRows = <Map<String, Object?>>[];
    for (final accountId in accountIds) {
      final rows = await txn.query(
        DatabaseTables.accounts,
        columns: ['id', 'status', 'is_deleted', 'user_id', 'currency'],
        where: 'id = ?',
        whereArgs: [accountId],
        limit: 1,
      );
      if (rows.isEmpty || (rows.single['is_deleted'] as num?)?.toInt() == 1) {
        throw StateError('Referenced account $accountId does not exist.');
      }
      final status = ((rows.single['status'] as String?) ?? 'active')
          .toLowerCase();
      if (status != 'active') {
        throw StateError(
          'Transactions can only use active accounts (account status is $status).',
        );
      }
      accountRows.add(rows.single);
    }
    if (accountRows.length > 1) {
      final owners = accountRows
          .map((row) => row['user_id'] as String?)
          .toSet();
      final currencies = accountRows
          .map((row) => (row['currency'] as String).toUpperCase())
          .toSet();
      if (owners.length != 1) {
        throw StateError(
          'A transaction cannot span accounts owned by different users.',
        );
      }
      if (currencies.length != 1) {
        throw StateError(
          'Transactions cannot span accounts with different currencies.',
        );
      }
    }
    return (accountRows.first['currency'] as String).toUpperCase();
  }

  /// Query transactions with joins to account names and category metadata
  Future<List<TransactionModel>> getTransactions({
    String? accountId,
    String? userId,
    String? currencyCode,
    String? type,
    String? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? searchQuery,
    String sortBy =
        'date_desc', // 'date_desc', 'date_asc', 'amount_desc', 'amount_asc'
    int? limit,
    int? offset,
  }) async {
    final db = await _dbManager.database;

    final whereClauses = <String>[
      't.is_deleted = 0',
      "sa.account_token IS NOT NULL AND sa.account_token != ''",
    ];
    final whereArgs = <dynamic>[];

    if (accountId != null && accountId.isNotEmpty) {
      whereClauses.add(
        '(t.source_account_id = ? OR t.destination_account_id = ?)',
      );
      whereArgs.addAll([accountId, accountId]);
    }
    if (userId != null) {
      if (userId == 'usr_demo_primary') {
        whereClauses.add('(sa.user_id = ? OR sa.user_id IS NULL)');
        whereArgs.add(userId);
      } else {
        whereClauses.add('sa.user_id = ?');
        whereArgs.add(userId);
      }
    }
    if (currencyCode != null && currencyCode.isNotEmpty) {
      whereClauses.add('sa.currency = ?');
      whereArgs.add(currencyCode);
    }
    if (type != null && type.isNotEmpty && type != 'all') {
      whereClauses.add('t.type = ?');
      whereArgs.add(type);
    }
    if (categoryId != null && categoryId.isNotEmpty && categoryId != 'all') {
      whereClauses.add('t.category_id = ?');
      whereArgs.add(categoryId);
    }
    if (startDate != null) {
      whereClauses.add('t.date >= ?');
      whereArgs.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      whereClauses.add('t.date <= ?');
      whereArgs.add(endDate.toIso8601String());
    }
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      whereClauses.add(
        '(t.description LIKE ? OR t.payee_payer LIKE ? OR t.reference_number LIKE ?)',
      );
      final term = '%${searchQuery.trim()}%';
      whereArgs.addAll([term, term, term]);
    }

    String orderClause;
    switch (sortBy) {
      case 'date_asc':
        orderClause = 't.date ASC, t.created_at ASC';
        break;
      case 'amount_desc':
        orderClause = 't.amount DESC, t.date DESC';
        break;
      case 'amount_asc':
        orderClause = 't.amount ASC, t.date DESC';
        break;
      case 'date_desc':
      default:
        orderClause = 't.date DESC, t.created_at DESC';
        break;
    }

    final query =
        '''
      SELECT 
        t.*,
        sa.name AS source_account_name,
        da.name AS destination_account_name,
        c.name AS category_name,
        c.icon AS category_icon,
        c.color AS category_color,
        (SELECT COUNT(*) FROM ${DatabaseTables.attachments} a WHERE a.transaction_id = t.id) AS attachment_count
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} sa ON t.source_account_id = sa.id
      LEFT JOIN ${DatabaseTables.accounts} da ON t.destination_account_id = da.id
      LEFT JOIN ${DatabaseTables.categories} c ON t.category_id = c.id
      WHERE ${whereClauses.join(' AND ')}
      ORDER BY $orderClause
      ${limit != null ? 'LIMIT $limit' : ''}
      ${offset != null ? 'OFFSET $offset' : ''}
    ''';

    final rows = await db.rawQuery(query, whereArgs);
    return rows.map((r) => TransactionModel.fromMap(r)).toList();
  }

  /// Get single transaction by ID with joined metadata and attachment count
  Future<TransactionModel?> getTransactionById(String transactionId) async {
    final db = await _dbManager.database;
    final query =
        '''
      SELECT 
        t.*,
        sa.name AS source_account_name,
        da.name AS destination_account_name,
        c.name AS category_name,
        c.icon AS category_icon,
        c.color AS category_color,
        (SELECT COUNT(*) FROM ${DatabaseTables.attachments} a WHERE a.transaction_id = t.id) AS attachment_count
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} sa ON t.source_account_id = sa.id
      LEFT JOIN ${DatabaseTables.accounts} da ON t.destination_account_id = da.id
      LEFT JOIN ${DatabaseTables.categories} c ON t.category_id = c.id
      WHERE t.id = ? AND t.is_deleted = 0
      LIMIT 1
    ''';

    final rows = await db.rawQuery(query, [transactionId]);
    if (rows.isEmpty) return null;
    return TransactionModel.fromMap(rows.first);
  }

  /// Calculates total spending and category breakdown for a specific account
  Future<Map<String, dynamic>> getAccountSpendingSummary(
    String accountId, {
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final db = await _dbManager.database;

    // 1. Total spending for the account in the period
    final totalResult = await db.rawQuery(
      '''
      SELECT 
        COUNT(*) AS tx_count,
        COALESCE(SUM(amount), 0.0) AS total_spending
      FROM ${DatabaseTables.transactions}
      WHERE is_deleted = 0 
        AND source_account_id = ?
        AND source_account_id IN (SELECT id FROM accounts WHERE account_token IS NOT NULL AND account_token != '')
        AND type = 'expense'
        AND date >= ? 
        AND date <= ?
      ''',
      [accountId, startDate.toIso8601String(), endDate.toIso8601String()],
    );

    final totalSpending =
        (totalResult.first['total_spending'] as num?)?.toDouble() ?? 0.0;
    final txCount = (totalResult.first['tx_count'] as num?)?.toInt() ?? 0;

    // 2. Spending breakdown by category
    final categoryRows = await db.rawQuery(
      '''
      SELECT 
        c.id AS category_id,
        COALESCE(c.name, 'Uncategorized') AS category_name,
        COALESCE(c.icon, 'category') AS category_icon,
        COALESCE(c.color, '0xFF10B981') AS category_color,
        COUNT(t.id) AS category_count,
        SUM(t.amount) AS category_amount
      FROM ${DatabaseTables.transactions} t
      LEFT JOIN ${DatabaseTables.categories} c ON t.category_id = c.id
      WHERE t.is_deleted = 0 
        AND t.source_account_id = ?
        AND t.source_account_id IN (SELECT id FROM accounts WHERE account_token IS NOT NULL AND account_token != '')
        AND t.type = 'expense'
        AND t.date >= ? 
        AND t.date <= ?
      GROUP BY c.id
      ORDER BY category_amount DESC
      ''',
      [accountId, startDate.toIso8601String(), endDate.toIso8601String()],
    );

    final categoryBreakdown = categoryRows.map((r) {
      final amt = (r['category_amount'] as num).toDouble();
      final pct = totalSpending > 0 ? (amt / totalSpending * 100) : 0.0;
      return {
        'categoryId': r['category_id'] as String?,
        'categoryName': r['category_name'] as String,
        'categoryIcon': r['category_icon'] as String,
        'categoryColor': r['category_color'] as String,
        'amount': amt,
        'count': (r['category_count'] as num).toInt(),
        'percentage': pct,
      };
    }).toList();

    return {
      'totalSpending': totalSpending,
      'transactionCount': txCount,
      'averagePerTransaction': txCount > 0 ? totalSpending / txCount : 0.0,
      'categoryBreakdown': categoryBreakdown,
    };
  }

  /// Calculates spending pattern trends for a specific account over daily, weekly, monthly, or yearly periods
  Future<List<Map<String, dynamic>>> getAccountSpendingTrend(
    String accountId, {
    required String periodType, // 'daily', 'weekly', 'monthly', 'yearly'
    required DateTime referenceDate,
  }) async {
    final db = await _dbManager.database;

    if (periodType == 'daily') {
      // 7 days of the reference week (Monday through Sunday)
      final monday = referenceDate.subtract(
        Duration(days: referenceDate.weekday - 1),
      );
      final start = DateTime(monday.year, monday.month, monday.day);
      final end = start.add(const Duration(days: 7));

      final rows = await db.rawQuery(
        '''
        SELECT 
          strftime('%Y-%m-%d', date) AS day_str,
          COALESCE(SUM(amount), 0.0) AS day_total
        FROM ${DatabaseTables.transactions}
        WHERE is_deleted = 0 
          AND source_account_id = ?
          AND type = 'expense'
          AND date >= ? 
          AND date < ?
        GROUP BY day_str
        ''',
        [accountId, start.toIso8601String(), end.toIso8601String()],
      );

      final mapByDay = {
        for (var r in rows)
          r['day_str'] as String: (r['day_total'] as num).toDouble(),
      };
      final dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      final result = <Map<String, dynamic>>[];

      for (int i = 0; i < 7; i++) {
        final d = start.add(Duration(days: i));
        final key =
            "${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}";
        result.add({
          'label': dayNames[i],
          'fullDate': key,
          'amount': mapByDay[key] ?? 0.0,
        });
      }
      return result;
    } else if (periodType == 'weekly') {
      // Weeks in reference month
      final firstDay = DateTime(referenceDate.year, referenceDate.month, 1);
      final lastDay = DateTime(
        referenceDate.year,
        referenceDate.month + 1,
        0,
        23,
        59,
        59,
      );

      final result = <Map<String, dynamic>>[];
      var curStart = firstDay;
      int weekIdx = 1;

      while (curStart.isBefore(lastDay)) {
        var curEnd = curStart.add(
          const Duration(days: 6, hours: 23, minutes: 59, seconds: 59),
        );
        if (curEnd.isAfter(lastDay)) curEnd = lastDay;

        final rows = await db.rawQuery(
          '''
          SELECT COALESCE(SUM(amount), 0.0) AS total
          FROM ${DatabaseTables.transactions}
          WHERE is_deleted = 0 
            AND source_account_id = ?
            AND type = 'expense'
            AND date >= ? 
            AND date <= ?
          ''',
          [accountId, curStart.toIso8601String(), curEnd.toIso8601String()],
        );

        final total = (rows.first['total'] as num?)?.toDouble() ?? 0.0;
        result.add({
          'label': 'W$weekIdx (${curStart.day}-${curEnd.day})',
          'shortLabel': 'W$weekIdx',
          'amount': total,
        });

        curStart = curStart.add(const Duration(days: 7));
        weekIdx++;
      }
      return result;
    } else if (periodType == 'monthly') {
      // 12 months in reference year
      final year = referenceDate.year;
      final start = DateTime(year, 1, 1);
      final end = DateTime(year, 12, 31, 23, 59, 59);

      final rows = await db.rawQuery(
        '''
        SELECT 
          strftime('%m', date) AS m_str,
          COALESCE(SUM(amount), 0.0) AS total
        FROM ${DatabaseTables.transactions}
        WHERE is_deleted = 0 
          AND source_account_id = ?
          AND type = 'expense'
          AND date >= ? 
          AND date <= ?
        GROUP BY m_str
        ''',
        [accountId, start.toIso8601String(), end.toIso8601String()],
      );

      final mapByMonth = {
        for (var r in rows)
          int.parse(r['m_str'] as String): (r['total'] as num).toDouble(),
      };
      final monthNames = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      final result = <Map<String, dynamic>>[];

      for (int m = 1; m <= 12; m++) {
        result.add({
          'label': monthNames[m - 1],
          'month': m,
          'amount': mapByMonth[m] ?? 0.0,
        });
      }
      return result;
    } else {
      // 'yearly': 5 years ending on reference year
      final currentYear = referenceDate.year;
      final result = <Map<String, dynamic>>[];

      for (int y = currentYear - 4; y <= currentYear; y++) {
        final start = DateTime(y, 1, 1);
        final end = DateTime(y, 12, 31, 23, 59, 59);

        final rows = await db.rawQuery(
          '''
          SELECT COALESCE(SUM(amount), 0.0) AS total
          FROM ${DatabaseTables.transactions}
          WHERE is_deleted = 0 
            AND source_account_id = ?
            AND type = 'expense'
            AND date >= ? 
            AND date <= ?
          ''',
          [accountId, start.toIso8601String(), end.toIso8601String()],
        );

        final total = (rows.first['total'] as num?)?.toDouble() ?? 0.0;
        result.add({'label': '$y', 'year': y, 'amount': total});
      }
      return result;
    }
  }

  /// Calculates total income, expense, and savings for a specified date range, tracking transfers separately
  Future<Map<String, double>> getCashFlowSummary(
    DateTime startDate,
    DateTime endDate, {
    String? accountId,
    String? userId,
    String? currencyCode,
  }) async {
    final db = await _dbManager.database;

    if (accountId != null && accountId.isNotEmpty) {
      final ownerGuard = userId == null
          ? ''
          : userId == 'usr_demo_primary'
          ? '''AND EXISTS (SELECT 1 FROM ${DatabaseTables.accounts} owner_account
              WHERE owner_account.id = ? AND (owner_account.user_id = ? OR owner_account.user_id IS NULL))'''
          : '''AND EXISTS (SELECT 1 FROM ${DatabaseTables.accounts} owner_account
              WHERE owner_account.id = ? AND owner_account.user_id = ?)''';
      final currencyGuard = currencyCode == null
          ? ''
          : 'AND EXISTS (SELECT 1 FROM ${DatabaseTables.accounts} currency_account WHERE currency_account.id = ? AND currency_account.currency = ?)';
      final result = await db.rawQuery(
        '''
        SELECT 
          SUM(CASE WHEN type = 'income' AND source_account_id = ? THEN amount ELSE 0 END) AS total_income,
          SUM(CASE WHEN type = 'expense' AND source_account_id = ? THEN amount ELSE 0 END) AS total_expense,
          SUM(CASE WHEN type = 'transfer' AND source_account_id = ? THEN amount ELSE 0 END) AS transfers_out,
          SUM(CASE WHEN type = 'transfer' AND destination_account_id = ? THEN amount ELSE 0 END) AS transfers_in
        FROM ${DatabaseTables.transactions}
        WHERE is_deleted = 0 
          AND date >= ? 
          AND date <= ?
          AND (source_account_id = ? OR destination_account_id = ?)
          AND source_account_id IN (SELECT id FROM accounts WHERE account_token IS NOT NULL AND account_token != '')
          $ownerGuard
          $currencyGuard
        ''',
        [
          accountId,
          accountId,
          accountId,
          accountId,
          startDate.toIso8601String(),
          endDate.toIso8601String(),
          accountId,
          accountId,
          if (userId != null) ...[accountId, userId],
          if (currencyCode != null) ...[accountId, currencyCode],
        ],
      );

      final row = result.first;
      final totalIncome = (row['total_income'] as num?)?.toDouble() ?? 0.0;
      final totalExpense = (row['total_expense'] as num?)?.toDouble() ?? 0.0;
      final transfersOut = (row['transfers_out'] as num?)?.toDouble() ?? 0.0;
      final transfersIn = (row['transfers_in'] as num?)?.toDouble() ?? 0.0;
      final totalTransfers = transfersOut + transfersIn;

      return {
        'income': totalIncome,
        'expense': totalExpense,
        'savings': totalIncome - totalExpense,
        'transfers': totalTransfers,
        'transfersOut': transfersOut,
        'transfersIn': transfersIn,
      };
    }

    String whereUser = '';
    final args = <dynamic>[
      startDate.toIso8601String(),
      endDate.toIso8601String(),
    ];
    if (userId != null) {
      if (userId == 'usr_demo_primary') {
        whereUser = 'AND (sa.user_id = ? OR sa.user_id IS NULL)';
        args.add(userId);
      } else {
        whereUser = 'AND sa.user_id = ?';
        args.add(userId);
      }
    }
    final currencyFilter = currencyCode == null ? '' : 'AND sa.currency = ?';
    if (currencyCode != null) args.add(currencyCode);
    final result = await db.rawQuery('''
      SELECT 
        SUM(CASE WHEN t.type = 'income' THEN t.amount ELSE 0 END) AS total_income,
        SUM(CASE WHEN t.type = 'expense' THEN t.amount ELSE 0 END) AS total_expense,
        SUM(CASE WHEN t.type = 'transfer' THEN t.amount ELSE 0 END) AS total_transfers
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} sa ON t.source_account_id = sa.id AND sa.account_token IS NOT NULL AND sa.account_token != ''
      WHERE t.is_deleted = 0 
        AND t.date >= ? 
        AND t.date <= ?
        $whereUser
        $currencyFilter
      ''', args);

    final row = result.first;
    final totalIncome = (row['total_income'] as num?)?.toDouble() ?? 0.0;
    final totalExpense = (row['total_expense'] as num?)?.toDouble() ?? 0.0;
    final totalTransfers = (row['total_transfers'] as num?)?.toDouble() ?? 0.0;

    return {
      'income': totalIncome,
      'expense': totalExpense,
      'savings': totalIncome - totalExpense,
      'transfers': totalTransfers,
      'transfersOut': totalTransfers,
      'transfersIn': totalTransfers,
    };
  }

  Future<DateTime?> getFirstTransactionDate({
    String? userId,
    String? accountId,
    String? categoryId,
    String? type,
    String? currencyCode,
  }) async {
    final db = await _dbManager.database;
    final clauses = <String>[
      't.is_deleted = 0',
      "sa.account_token IS NOT NULL AND sa.account_token != ''",
    ];
    final args = <dynamic>[];
    if (accountId != null && accountId.isNotEmpty) {
      clauses.add('(t.source_account_id = ? OR t.destination_account_id = ?)');
      args.addAll([accountId, accountId]);
    }
    if (categoryId != null && categoryId.isNotEmpty) {
      clauses.add('t.category_id = ?');
      args.add(categoryId);
    }
    if (type != null && type.isNotEmpty && type != 'all') {
      clauses.add('t.type = ?');
      args.add(type);
    }
    if (userId != null) {
      clauses.add(
        userId == 'usr_demo_primary'
            ? '(sa.user_id = ? OR sa.user_id IS NULL)'
            : 'sa.user_id = ?',
      );
      args.add(userId);
    }
    if (currencyCode != null && currencyCode.isNotEmpty) {
      clauses.add('sa.currency = ?');
      args.add(currencyCode);
    }
    final rows = await db.rawQuery('''
      SELECT MIN(t.date) AS first_date
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} sa ON t.source_account_id = sa.id
      WHERE ${clauses.join(' AND ')}
    ''', args);
    final value = rows.first['first_date'] as String?;
    return value == null ? null : DateTime.tryParse(value);
  }

  /// Expenses grouped by category for donut / pie charts
  Future<List<Map<String, dynamic>>> getCategorySpendingSummary(
    DateTime startDate,
    DateTime endDate, {
    String? accountId,
    String? userId,
    String? currencyCode,
  }) async {
    final db = await _dbManager.database;

    String whereAccount = '';
    final args = [
      startDate.toIso8601String(),
      endDate.toIso8601String(),
      if (currencyCode != null && currencyCode.isNotEmpty) currencyCode,
    ];
    final whereCurrency = currencyCode == null || currencyCode.isEmpty
        ? ''
        : 'AND sa.currency = ?';

    if (accountId != null && accountId.isNotEmpty) {
      whereAccount = userId == null
          ? 'AND t.source_account_id = ?'
          : userId == 'usr_demo_primary'
          ? 'AND t.source_account_id = ? AND (sa.user_id = ? OR sa.user_id IS NULL)'
          : 'AND t.source_account_id = ? AND sa.user_id = ?';
      args.add(accountId);
      if (userId != null) args.add(userId);
    } else if (userId != null) {
      if (userId == 'usr_demo_primary') {
        whereAccount = 'AND (sa.user_id = ? OR sa.user_id IS NULL)';
        args.add(userId);
      } else {
        whereAccount = 'AND sa.user_id = ?';
        args.add(userId);
      }
    }

    final rows = await db.rawQuery('''
      SELECT 
        COALESCE(c.id, 'uncategorized') AS category_id,
        COALESCE(c.name, 'Uncategorized') AS category_name,
        COALESCE(c.icon, 'category') AS category_icon,
        COALESCE(c.color, '#EF4444') AS category_color,
        SUM(t.amount) AS total_amount
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} sa ON t.source_account_id = sa.id AND sa.account_token IS NOT NULL AND sa.account_token != ''
      LEFT JOIN ${DatabaseTables.categories} c ON t.category_id = c.id
      WHERE t.is_deleted = 0 
        AND t.type = 'expense'
        AND t.date >= ? 
        AND t.date <= ?
        $whereCurrency
        $whereAccount
      GROUP BY category_id, category_name, category_icon, category_color
      ORDER BY total_amount DESC
      ''', args);

    return rows
        .map(
          (r) => {
            'categoryId': r['category_id'] as String,
            'categoryName': r['category_name'] as String,
            'categoryIcon': r['category_icon'] as String,
            'categoryColor': r['category_color'] as String,
            'amount': (r['total_amount'] as num).toDouble(),
          },
        )
        .toList();
  }

  /// Income grouped by category for income distribution / pie charts
  Future<List<Map<String, dynamic>>> getCategoryIncomeSummary(
    DateTime startDate,
    DateTime endDate, {
    String? accountId,
    String? userId,
    String? currencyCode,
  }) async {
    final db = await _dbManager.database;

    String whereAccount = '';
    final args = [
      startDate.toIso8601String(),
      endDate.toIso8601String(),
      if (currencyCode != null && currencyCode.isNotEmpty) currencyCode,
    ];
    final whereCurrency = currencyCode == null || currencyCode.isEmpty
        ? ''
        : 'AND sa.currency = ?';

    if (accountId != null && accountId.isNotEmpty) {
      whereAccount = userId == null
          ? 'AND (t.source_account_id = ? OR t.destination_account_id = ?)'
          : userId == 'usr_demo_primary'
          ? 'AND (t.source_account_id = ? OR t.destination_account_id = ?) AND (sa.user_id = ? OR sa.user_id IS NULL)'
          : 'AND (t.source_account_id = ? OR t.destination_account_id = ?) AND sa.user_id = ?';
      args.addAll([accountId, accountId]);
      if (userId != null) args.add(userId);
    } else if (userId != null) {
      if (userId == 'usr_demo_primary') {
        whereAccount = 'AND (sa.user_id = ? OR sa.user_id IS NULL)';
        args.add(userId);
      } else {
        whereAccount = 'AND sa.user_id = ?';
        args.add(userId);
      }
    }

    final rows = await db.rawQuery('''
      SELECT 
        COALESCE(c.id, 'uncategorized') AS category_id,
        COALESCE(c.name, 'Uncategorized') AS category_name,
        COALESCE(c.icon, 'category') AS category_icon,
        COALESCE(c.color, '#10B981') AS category_color,
        SUM(t.amount) AS total_amount
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} sa ON t.source_account_id = sa.id AND sa.account_token IS NOT NULL AND sa.account_token != ''
      LEFT JOIN ${DatabaseTables.categories} c ON t.category_id = c.id
      WHERE t.is_deleted = 0 
        AND t.type = 'income'
        AND t.date >= ? 
        AND t.date <= ?
        $whereCurrency
        $whereAccount
      GROUP BY category_id, category_name, category_icon, category_color
      ORDER BY total_amount DESC
      ''', args);

    return rows
        .map(
          (r) => {
            'categoryId': r['category_id'] as String,
            'categoryName': r['category_name'] as String,
            'categoryIcon': r['category_icon'] as String,
            'categoryColor': r['category_color'] as String,
            'amount': (r['total_amount'] as num).toDouble(),
          },
        )
        .toList();
  }

  /// Aggregates inflows, outflows, direct expenses, transfers, and balances across accounts
  Future<List<Map<String, dynamic>>> getAccountFlowSummary(
    DateTime startDate,
    DateTime endDate, {
    String? accountId,
    String? userId,
    String? currencyCode,
  }) async {
    final db = await _dbManager.database;

    var whereClause = (accountId != null && accountId.isNotEmpty)
        ? "WHERE a.is_deleted = 0 AND a.account_token IS NOT NULL AND a.account_token != '' AND a.id = ?"
        : "WHERE a.is_deleted = 0 AND a.account_token IS NOT NULL AND a.account_token != ''";
    final args = <dynamic>[
      startDate.toIso8601String(),
      endDate.toIso8601String(),
      if (accountId != null && accountId.isNotEmpty) accountId,
    ];
    if (userId != null) {
      whereClause += userId == 'usr_demo_primary'
          ? ' AND (a.user_id = ? OR a.user_id IS NULL)'
          : ' AND a.user_id = ?';
      args.add(userId);
    }
    if (currencyCode != null && currencyCode.isNotEmpty) {
      whereClause += ' AND a.currency = ?';
      args.add(currencyCode);
    }

    final rows = await db.rawQuery('''
      SELECT 
        a.id AS account_id,
        a.name AS account_name,
        a.type AS account_type,
        a.current_balance AS current_balance,
        COALESCE(SUM(CASE WHEN t.type = 'income' AND t.source_account_id = a.id THEN t.amount ELSE 0 END), 0) AS direct_income,
        COALESCE(SUM(CASE WHEN t.type = 'expense' AND t.source_account_id = a.id THEN t.amount ELSE 0 END), 0) AS direct_expense,
        COALESCE(SUM(CASE WHEN t.type = 'transfer' AND t.destination_account_id = a.id THEN t.amount ELSE 0 END), 0) AS transfers_in,
        COALESCE(SUM(CASE WHEN t.type = 'transfer' AND t.source_account_id = a.id THEN t.amount ELSE 0 END), 0) AS transfers_out,
        COUNT(t.id) AS tx_count
      FROM ${DatabaseTables.accounts} a
      LEFT JOIN ${DatabaseTables.transactions} t 
        ON (t.source_account_id = a.id OR t.destination_account_id = a.id)
        AND t.is_deleted = 0
        AND t.date >= ?
        AND t.date <= ?
      $whereClause
      GROUP BY a.id, a.name, a.type, a.current_balance
      ORDER BY (direct_income + transfers_in + direct_expense + transfers_out) DESC, a.name ASC
      ''', args);

    return rows.map((r) {
      final directIncome = (r['direct_income'] as num?)?.toDouble() ?? 0.0;
      final directExpense = (r['direct_expense'] as num?)?.toDouble() ?? 0.0;
      final transfersIn = (r['transfers_in'] as num?)?.toDouble() ?? 0.0;
      final transfersOut = (r['transfers_out'] as num?)?.toDouble() ?? 0.0;
      final totalInflow = directIncome + transfersIn;
      final totalOutflow = directExpense + transfersOut;
      final netFlow = totalInflow - totalOutflow;

      return {
        'accountId': r['account_id'] as String,
        'accountName': r['account_name'] as String,
        'accountType': r['account_type'] as String,
        'currentBalance': (r['current_balance'] as num?)?.toDouble() ?? 0.0,
        'income': directIncome,
        'expense': directExpense,
        'transfersIn': transfersIn,
        'transfersOut': transfersOut,
        'totalInflow': totalInflow,
        'totalOutflow': totalOutflow,
        'netFlow': netFlow,
        'txCount': (r['tx_count'] as num?)?.toInt() ?? 0,
      };
    }).toList();
  }

  /// Income grouped by payer / source
  Future<List<Map<String, dynamic>>> getIncomeBySourceSummary(
    DateTime startDate,
    DateTime endDate,
  ) async {
    final db = await _dbManager.database;

    final rows = await db.rawQuery(
      '''
      SELECT 
        COALESCE(NULLIF(t.payee_payer, ''), 'Direct Income') AS source_name,
        SUM(t.amount) AS total_amount,
        COUNT(t.id) AS tx_count
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} sa ON t.source_account_id = sa.id AND sa.account_token IS NOT NULL AND sa.account_token != ''
      WHERE t.is_deleted = 0 
        AND t.type = 'income'
        AND t.date >= ? 
        AND t.date <= ?
      GROUP BY source_name
      ORDER BY total_amount DESC
      LIMIT 10
      ''',
      [startDate.toIso8601String(), endDate.toIso8601String()],
    );

    return rows
        .map(
          (r) => {
            'sourceName': r['source_name'] as String,
            'amount': (r['total_amount'] as num).toDouble(),
            'count': (r['tx_count'] as num).toInt(),
          },
        )
        .toList();
  }

  /// Monthly comparison data for multi-month trends
  Future<List<Map<String, dynamic>>> getMonthlyTrends({
    int monthsCount = 6,
    String? accountId,
    String? userId,
    DateTime? startDate,
    DateTime? endDate,
    String? currencyCode,
  }) async {
    final db = await _dbManager.database;
    final now = DateTime.now();
    final start = startDate == null
        ? DateTime(now.year, now.month - monthsCount + 1, 1)
        : DateTime(startDate.year, startDate.month, 1);
    final end = endDate ?? now;
    if (end.isBefore(start)) {
      throw ArgumentError.value(
        endDate,
        'endDate',
        'Must not precede startDate.',
      );
    }
    final effectiveMonths =
        (end.year - start.year) * 12 + end.month - start.month + 1;

    String whereAccount = '';
    final args = <dynamic>[start.toIso8601String(), end.toIso8601String()];

    if (accountId != null && accountId.isNotEmpty) {
      whereAccount =
          'AND (t.source_account_id = ? OR t.destination_account_id = ?)';
      args.addAll([accountId, accountId]);
    }
    if (userId != null) {
      if (userId == 'usr_demo_primary') {
        whereAccount += ' AND (sa.user_id = ? OR sa.user_id IS NULL)';
        args.add(userId);
      } else {
        whereAccount += ' AND sa.user_id = ?';
        args.add(userId);
      }
    }
    if (currencyCode != null && currencyCode.isNotEmpty) {
      whereAccount += ' AND sa.currency = ?';
      args.add(currencyCode);
    }

    final rows = await db.rawQuery('''
      SELECT 
        strftime('%Y-%m', t.date) AS month_str,
        SUM(CASE WHEN t.type = 'income' THEN t.amount ELSE 0 END) AS total_income,
        SUM(CASE WHEN t.type = 'expense' THEN t.amount ELSE 0 END) AS total_expense,
        SUM(CASE WHEN t.type = 'transfer' THEN t.amount ELSE 0 END) AS total_transfers
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} sa ON t.source_account_id = sa.id AND sa.account_token IS NOT NULL AND sa.account_token != ''
      WHERE t.is_deleted = 0
        AND COALESCE(t.status, 'completed') = 'completed'
        AND t.date >= ? AND t.date <= ?
        $whereAccount
      GROUP BY month_str
      ORDER BY month_str ASC
      ''', args);

    final resultMap = <String, Map<String, dynamic>>{};
    for (final r in rows) {
      final monthStr = r['month_str'] as String;
      resultMap[monthStr] = {
        'income': (r['total_income'] as num?)?.toDouble() ?? 0.0,
        'expense': (r['total_expense'] as num?)?.toDouble() ?? 0.0,
        'transfers': (r['total_transfers'] as num?)?.toDouble() ?? 0.0,
      };
    }

    const monthNames = [
      '',
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    final List<Map<String, dynamic>> trends = [];
    double? prevSavings;

    for (int i = 0; i < effectiveMonths; i++) {
      final dt = DateTime(start.year, start.month + i, 1);
      final monthStr = "${dt.year}-${dt.month.toString().padLeft(2, '0')}";
      final label =
          "${monthNames[dt.month]} '${dt.year.toString().substring(2)}";
      final data = resultMap[monthStr];
      final income = data?['income'] ?? 0.0;
      final expense = data?['expense'] ?? 0.0;
      final transfers = data?['transfers'] ?? 0.0;
      final savings = income - expense;
      final savingsRate = income > 0
          ? (savings / income * 100).clamp(-100.0, 100.0)
          : 0.0;

      double momGrowth = 0.0;
      if (prevSavings != null) {
        if (prevSavings == 0) {
          momGrowth = savings > 0 ? 100.0 : (savings < 0 ? -100.0 : 0.0);
        } else {
          momGrowth = ((savings - prevSavings) / prevSavings.abs() * 100).clamp(
            -999.0,
            999.0,
          );
        }
      }
      prevSavings = savings;

      trends.add({
        'month': monthStr,
        'monthLabel': label,
        'year': dt.year,
        'monthNum': dt.month,
        'income': income,
        'expense': expense,
        'transfers': transfers,
        'savings': savings,
        'savingsRate': savingsRate,
        'momGrowth': momGrowth,
      });
    }

    return trends;
  }

  /// Multi-month category trends for income and expense
  Future<List<Map<String, dynamic>>> getMultiMonthCategoryTrends({
    int monthsCount = 6,
    String? accountId,
    String? userId,
    DateTime? startDate,
    DateTime? endDate,
    String? currencyCode,
  }) async {
    final db = await _dbManager.database;
    final now = DateTime.now();
    final start = startDate == null
        ? DateTime(now.year, now.month - monthsCount + 1, 1)
        : DateTime(startDate.year, startDate.month, 1);
    final end = endDate ?? now;
    if (end.isBefore(start)) {
      throw ArgumentError.value(
        endDate,
        'endDate',
        'Must not precede startDate.',
      );
    }

    final whereAccount = (accountId != null && accountId.isNotEmpty)
        ? 'AND (t.source_account_id = ? OR t.destination_account_id = ?)'
        : '';
    var userClause = '';
    final args = <dynamic>[
      start.toIso8601String(),
      end.toIso8601String(),
      if (accountId != null && accountId.isNotEmpty) ...[accountId, accountId],
    ];
    if (userId != null) {
      userClause = userId == 'usr_demo_primary'
          ? 'AND (sa.user_id = ? OR sa.user_id IS NULL)'
          : 'AND sa.user_id = ?';
      args.add(userId);
    }
    if (currencyCode != null && currencyCode.isNotEmpty) {
      userClause += ' AND sa.currency = ?';
      args.add(currencyCode);
    }

    final rows = await db.rawQuery('''
      SELECT 
        strftime('%Y-%m', t.date) AS month_str,
        t.type AS tx_type,
        COALESCE(c.id, 'uncategorized') AS category_id,
        COALESCE(c.name, 'Uncategorized') AS category_name,
        COALESCE(c.color, '#3B82F6') AS category_color,
        COALESCE(c.icon, 'category') AS category_icon,
        SUM(t.amount) AS total_amount
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} sa ON t.source_account_id = sa.id AND sa.account_token IS NOT NULL AND sa.account_token != ''
      LEFT JOIN ${DatabaseTables.categories} c ON t.category_id = c.id
      WHERE t.is_deleted = 0 
        AND COALESCE(t.status, 'completed') = 'completed'
        AND (t.type = 'income' OR t.type = 'expense')
        AND t.date >= ? AND t.date <= ?
        $whereAccount
        $userClause
      GROUP BY month_str, t.type, category_id, category_name, category_color, category_icon
      ORDER BY month_str ASC, total_amount DESC
      ''', args);

    return rows
        .map(
          (r) => {
            'month': r['month_str'] as String,
            'type': r['tx_type'] as String,
            'categoryId': r['category_id'] as String,
            'categoryName': r['category_name'] as String,
            'categoryColor': r['category_color'] as String,
            'categoryIcon': r['category_icon'] as String,
            'amount': (r['total_amount'] as num?)?.toDouble() ?? 0.0,
          },
        )
        .toList();
  }
}
