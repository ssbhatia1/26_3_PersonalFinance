import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../../core/services/crypto_utils.dart';
import '../../../../core/sync/sync_outbox_repository.dart';
import '../models/account.dart';
import '../models/account_adjustment.dart';
import '../models/account_validation.dart';

class AccountRepository {
  final AppDatabase _dbManager;
  final SyncOutboxRepository _syncOutbox;
  final _uuid = const Uuid();

  AccountRepository([
    AppDatabase? dbManager,
    SyncOutboxRepository? syncOutboxRepository,
  ]) : _dbManager = dbManager ?? AppDatabase.instance,
       _syncOutbox = syncOutboxRepository ?? const SyncOutboxRepository();

  Future<List<Account>> getAllAccounts({
    bool includeDeleted = false,
    String? userId,
    String? sessionToken,
    String? statusFilter,
  }) async {
    final db = await _dbManager.database;
    final whereClauses = <String>[];
    final whereArgs = <dynamic>[];

    if (!includeDeleted) {
      whereClauses.add('is_deleted = 0');
    }

    // Strictly enforce tokenization: never return accounts without an authentic security token
    whereClauses.add("account_token IS NOT NULL AND account_token != ''");

    // Resolve userId from sessionToken if provided
    String? effectiveUserId = userId;
    if (effectiveUserId == null &&
        sessionToken != null &&
        sessionToken.isNotEmpty) {
      final sessionMaps = await db.query(
        DatabaseTables.userSessions,
        columns: ['user_id'],
        where: 'token = ?',
        whereArgs: [sessionToken],
        limit: 1,
      );
      if (sessionMaps.isNotEmpty) {
        effectiveUserId = sessionMaps.first['user_id'] as String?;
      }
    }

    if (effectiveUserId != null) {
      if (effectiveUserId == 'usr_demo_primary') {
        whereClauses.add('(user_id = ? OR user_id IS NULL)');
        whereArgs.add(effectiveUserId);
      } else {
        whereClauses.add('user_id = ?');
        whereArgs.add(effectiveUserId);
      }
    }

    if (statusFilter != null && statusFilter.trim().isNotEmpty) {
      final normalizedStatus = AccountValidation.normalizeStatus(statusFilter);
      whereClauses.add('LOWER(status) = ?');
      whereArgs.add(normalizedStatus);
    }

    final where = whereClauses.isNotEmpty ? whereClauses.join(' AND ') : null;
    final maps = await db.query(
      DatabaseTables.accounts,
      where: where,
      whereArgs: whereArgs.isNotEmpty ? whereArgs : null,
      orderBy: 'name ASC',
    );
    return maps.map((m) => Account.fromMap(m)).toList();
  }

  Future<Account?> getAccountById(
    String id, {
    String? userId,
    bool includeDeleted = true,
  }) async {
    final db = await _dbManager.database;
    final whereClauses = <String>[
      'id = ?',
      "account_token IS NOT NULL AND account_token != ''",
    ];
    final whereArgs = <dynamic>[id];

    if (!includeDeleted) {
      whereClauses.add('is_deleted = 0');
    }
    if (userId != null) {
      if (userId == 'usr_demo_primary') {
        whereClauses.add('(user_id = ? OR user_id IS NULL)');
        whereArgs.add(userId);
      } else {
        whereClauses.add('user_id = ?');
        whereArgs.add(userId);
      }
    }

    final maps = await db.query(
      DatabaseTables.accounts,
      where: whereClauses.join(' AND '),
      whereArgs: whereArgs,
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return Account.fromMap(maps.first);
  }

  /// Finds an account by its unique cryptographic security token or ID
  Future<Account?> getAccountByToken(String token, {String? userId}) async {
    final db = await _dbManager.database;
    final cleanToken = token.trim();
    if (cleanToken.isEmpty) return null;

    final whereClauses = <String>[
      "(account_token = ? OR id = ?)",
      "account_token IS NOT NULL AND account_token != ''",
    ];
    final whereArgs = <dynamic>[cleanToken, cleanToken];

    if (userId != null) {
      if (userId == 'usr_demo_primary') {
        whereClauses.add('(user_id = ? OR user_id IS NULL)');
        whereArgs.add(userId);
      } else {
        whereClauses.add('user_id = ?');
        whereArgs.add(userId);
      }
    }

    final maps = await db.query(
      DatabaseTables.accounts,
      where: whereClauses.join(' AND '),
      whereArgs: whereArgs,
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return Account.fromMap(maps.first);
  }

  /// Cleans all untokenized data and sample accounts across the database
  Future<void> cleanUntokenizedAccounts() async {
    await _dbManager.cleanUntokenizedData();
  }

  Future<void> createAccount(Account account) async {
    final validated = _validateForCreate(account);
    final db = await _dbManager.database;
    final token =
        (validated.accountToken != null && validated.accountToken!.isNotEmpty)
        ? validated.accountToken!
        : (validated.maskedReference != null &&
                  validated.maskedReference!.isNotEmpty
              ? CryptoUtils.tokenizeSensitiveReference(
                  validated.maskedReference!,
                )['surrogateToken']!
              : CryptoUtils.generateAccountToken());

    final accountWithToken = validated.copyWith(accountToken: token);

    await db.transaction((txn) async {
      final existing = await txn.query(
        DatabaseTables.accounts,
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [accountWithToken.id],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw const AccountValidationException(
          'An account with this ID already exists.',
        );
      }
      await txn.insert(
        DatabaseTables.accounts,
        accountWithToken.toMap(),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );

      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: accountWithToken.userId,
        entityType: 'account',
        entityId: accountWithToken.id,
        operation: 'create',
        payload: _accountSyncPayload(accountWithToken),
      );

      await txn.insert(DatabaseTables.auditLogs, {
        'id': _uuid.v4(),
        'entity_type': 'ACCOUNT',
        'entity_id': accountWithToken.id,
        'action': 'CREATE',
        'previous_value_json': null,
        'new_value_json': jsonEncode(accountWithToken.toMap()),
        'timestamp': DateTime.now().toIso8601String(),
      });

      try {
        final tokenId = _uuid.v4();
        await txn.insert(DatabaseTables.sensitiveTokens, {
          'token_id': tokenId,
          'user_id': accountWithToken.userId ?? 'usr_demo_primary',
          'masked_value':
              accountWithToken.maskedReference ??
              '•••• ${accountWithToken.id.substring(accountWithToken.id.length >= 4 ? accountWithToken.id.length - 4 : 0)}',
          'tokenized_surrogate': token,
          'created_at': DateTime.now().toIso8601String(),
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      } catch (_) {}
    });
  }

  Future<void> updateAccount(Account account, {String? userId}) async {
    final db = await _dbManager.database;

    await db.transaction((txn) async {
      final ownerClause = _ownerClause(userId);
      final existingRows = await txn.query(
        DatabaseTables.accounts,
        where: 'id = ? AND is_deleted = 0$ownerClause',
        whereArgs: [account.id, ..._ownerArgs(userId)],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        if (userId != null) {
          throw const AccountValidationException('Account not found.');
        }
        return;
      }

      final existingAcc = Account.fromMap(existingRows.single);
      final token =
          (account.accountToken != null && account.accountToken!.isNotEmpty)
          ? account.accountToken!
          : existingAcc.token;

      // Preserve immutable currency, opening balance, and current balance
      // during metadata updates so ledger reconciliation stays intact.
      final validated = _validateForUpdate(account, existingAcc, token);

      final updatedCount = await txn.update(
        DatabaseTables.accounts,
        validated.toMap(),
        where: 'id = ?',
        whereArgs: [validated.id],
      );
      if (updatedCount == 0) return;

      final hasSyncState = validated.userId == null
          ? false
          : (await txn.query(
              'sync_state',
              columns: ['entity_id'],
              where: 'owner_id = ? AND entity_type = ? AND entity_id = ?',
              whereArgs: [validated.userId, 'account', validated.id],
              limit: 1,
            )).isNotEmpty;
      final payloadChanged =
          jsonEncode(_accountSyncPayload(existingAcc)) !=
          jsonEncode(_accountSyncPayload(validated));
      if (!hasSyncState || payloadChanged) {
        await _syncOutbox.enqueueLinkedMutation(
          transaction: txn,
          localOwnerId: validated.userId,
          entityType: 'account',
          entityId: validated.id,
          operation: 'update',
          payload: _accountSyncPayload(validated),
        );
      }

      await txn.insert(DatabaseTables.auditLogs, {
        'id': _uuid.v4(),
        'entity_type': 'ACCOUNT',
        'entity_id': validated.id,
        'action': 'UPDATE',
        'previous_value_json': jsonEncode(existingAcc.toMap()),
        'new_value_json': jsonEncode(validated.toMap()),
        'timestamp': DateTime.now().toIso8601String(),
      });

      try {
        await txn.insert(DatabaseTables.sensitiveTokens, {
          'token_id': 'tok_id_${validated.id}',
          'user_id': validated.userId ?? 'usr_demo_primary',
          'masked_value':
              validated.maskedReference ??
              '•••• ${validated.id.substring(validated.id.length >= 4 ? validated.id.length - 4 : 0)}',
          'tokenized_surrogate': token,
          'created_at': DateTime.now().toIso8601String(),
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      } catch (_) {}
    });
  }

  /// Updates an account's operational status ('active', 'frozen', 'closed')
  /// without modifying or deleting any historical transactions or balances.
  Future<void> updateAccountStatus(
    String id,
    String status, {
    String? userId,
  }) async {
    final normalizedStatus = AccountValidation.normalizeStatus(status);
    final db = await _dbManager.database;

    await db.transaction((txn) async {
      final ownerClause = _ownerClause(userId);
      final existingRows = await txn.query(
        DatabaseTables.accounts,
        where: 'id = ? AND is_deleted = 0$ownerClause',
        whereArgs: [id, ..._ownerArgs(userId)],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        throw const AccountValidationException('Account not found.');
      }
      final existingAcc = Account.fromMap(existingRows.single);
      final updatedAcc = existingAcc.copyWith(status: normalizedStatus);

      await txn.update(
        DatabaseTables.accounts,
        {'status': normalizedStatus},
        where: 'id = ?',
        whereArgs: [id],
      );

      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: existingAcc.userId,
        entityType: 'account',
        entityId: id,
        operation: 'update',
        payload: _accountSyncPayload(updatedAcc),
      );

      await txn.insert(DatabaseTables.auditLogs, {
        'id': _uuid.v4(),
        'entity_type': 'ACCOUNT',
        'entity_id': id,
        'action': normalizedStatus == 'closed' ? 'ARCHIVE' : 'STATUS_UPDATE',
        'previous_value_json': jsonEncode({'status': existingAcc.status}),
        'new_value_json': jsonEncode({'status': normalizedStatus}),
        'timestamp': DateTime.now().toIso8601String(),
      });
    });
  }

  /// Archives an account by setting its status to 'closed' while preserving all history.
  Future<void> archiveAccount(String id, {String? userId}) async {
    await updateAccountStatus(id, 'closed', userId: userId);
  }

  /// Rotates the cryptographic security token of an existing account
  Future<Account> rotateAccountToken(String accountId, {String? userId}) async {
    final account = await getAccountById(accountId, userId: userId);
    if (account == null) {
      throw const AccountValidationException('Account not found');
    }

    final newToken = CryptoUtils.generateAccountToken();
    final updated = account.copyWith(accountToken: newToken);
    await updateAccount(updated, userId: userId);
    return updated;
  }

  Future<Map<String, int>> _queryReferenceBreakdown(
    DatabaseExecutor executor,
    String accountId,
  ) async {
    Future<int> count(String sql, List<Object?> args) async {
      final rows = await executor.rawQuery(sql, args);
      return (rows.first.values.first as num?)?.toInt() ?? 0;
    }

    final transactions = await count(
      'SELECT COUNT(*) FROM ${DatabaseTables.transactions} '
      'WHERE is_deleted = 0 AND (source_account_id = ? OR destination_account_id = ?)',
      [accountId, accountId],
    );
    final recurring = await count(
      'SELECT COUNT(*) FROM ${DatabaseTables.recurringTransactions} '
      'WHERE is_active = 1 AND (source_account_id = ? OR destination_account_id = ?)',
      [accountId, accountId],
    );
    final budgets = await count(
      'SELECT COUNT(*) FROM ${DatabaseTables.budgets} '
      'WHERE is_deleted = 0 AND account_id = ?',
      [accountId],
    );
    final loans = await count(
      'SELECT COUNT(*) FROM ${DatabaseTables.loans} WHERE account_id = ?',
      [accountId],
    );
    final loanRepayments = await count(
      'SELECT COUNT(*) FROM ${DatabaseTables.loanRepayments} WHERE account_id = ?',
      [accountId],
    );
    final paymentRecords = await count(
      'SELECT COUNT(*) FROM ${DatabaseTables.paymentRecords} '
      'WHERE source_account_id = ? OR destination_account_id = ?',
      [accountId, accountId],
    );
    final financialGoals = await count(
      'SELECT COUNT(*) FROM ${DatabaseTables.financialGoals} WHERE linked_account_id = ?',
      [accountId],
    );
    final investments = await count(
      'SELECT COUNT(*) FROM ${DatabaseTables.investments} '
      'WHERE is_deleted = 0 AND account_id = ?',
      [accountId],
    );
    final attachments = await count(
      'SELECT COUNT(*) FROM ${DatabaseTables.attachments} WHERE account_id = ?',
      [accountId],
    );
    final adjustments = await count(
      'SELECT COUNT(*) FROM ${DatabaseTables.accountAdjustments} WHERE account_id = ?',
      [accountId],
    );
    final householdShares = await count(
      'SELECT COUNT(*) FROM ${DatabaseTables.householdAccountShares} '
      'WHERE account_id = ? AND revoked_at IS NULL',
      [accountId],
    );

    return {
      'transactions': transactions,
      'recurringTransactions': recurring,
      'budgets': budgets,
      'loans': loans,
      'loanRepayments': loanRepayments,
      'paymentRecords': paymentRecords,
      'financialGoals': financialGoals,
      'investments': investments,
      'attachments': attachments,
      'adjustments': adjustments,
      'householdShares': householdShares,
    };
  }

  Future<bool> hasActiveReferences(String accountId) async {
    final db = await _dbManager.database;
    final breakdown = await _queryReferenceBreakdown(db, accountId);
    return breakdown.values.any((count) => count > 0);
  }

  /// Get stats about an account prior to deletion or archiving.
  Future<Map<String, dynamic>> getAccountTransactionStats(
    String id, {
    String? userId,
  }) async {
    final db = await _dbManager.database;
    final account = await getAccountById(
      id,
      userId: userId,
      includeDeleted: false,
    );
    if (account == null) {
      throw const AccountValidationException('Account not found.');
    }
    final breakdown = await _queryReferenceBreakdown(db, id);
    final txCount = breakdown['transactions'] ?? 0;
    final totalReferences = breakdown.values.fold<int>(0, (a, b) => a + b);
    return {
      'transactionCount': txCount,
      'totalReferenceCount': totalReferences,
      'hasActiveReferences': totalReferences > 0,
      'referenceBreakdown': breakdown,
      'currentBalance': account?.currentBalance ?? 0.0,
      'currency': account?.currency ?? 'INR',
      'accountName': account?.name ?? 'Account',
    };
  }

  /// Safely soft-deletes an account ONLY when no active financial history exists.
  /// Matches the backend contract (`409 CONFLICT`): accounts with active financial
  /// references throw [AccountHasHistoryException] and must be archived instead,
  /// ensuring associated transactions and paired balances are never silently deleted.
  Future<void> deleteAccount(String id, {String? userId}) async {
    final db = await _dbManager.database;

    await db.transaction((txn) async {
      final ownerClause = _ownerClause(userId);
      final accountMaps = await txn.query(
        DatabaseTables.accounts,
        where: 'id = ? AND is_deleted = 0$ownerClause',
        whereArgs: [id, ..._ownerArgs(userId)],
        limit: 1,
      );

      if (accountMaps.isEmpty) return;
      final acc = Account.fromMap(accountMaps.first);

      final breakdown = await _queryReferenceBreakdown(txn, id);
      final hasHistory = breakdown.values.any((count) => count > 0);
      if (hasHistory) {
        throw AccountHasHistoryException(
          id,
          'Account "${acc.name}" has existing financial history and cannot be '
          'deleted. Archive (close) the account instead to preserve ledger history.',
        );
      }

      // Safe soft-delete for unreferenced accounts only
      await txn.update(
        DatabaseTables.accounts,
        {'is_deleted': 1, 'status': 'closed'},
        where: 'id = ?',
        whereArgs: [id],
      );
      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: acc.userId,
        entityType: 'account',
        entityId: id,
        operation: 'delete',
        payload: {'id': id},
      );

      await txn.insert(DatabaseTables.auditLogs, {
        'id': _uuid.v4(),
        'entity_type': 'ACCOUNT',
        'entity_id': id,
        'action': 'DELETE',
        'previous_value_json': jsonEncode(acc.toMap()),
        'new_value_json': null,
        'timestamp': DateTime.now().toIso8601String(),
      });
    });
  }

  Future<void> softDeleteAccount(String id, {String? userId}) async {
    await deleteAccount(id, userId: userId);
  }

  /// Computes local SQLite ledger reconciliation against completed transactions.
  Future<AccountReconciliation> reconcileAccount(
    String accountId, {
    String? userId,
  }) async {
    final db = await _dbManager.database;
    final ownerClause = _ownerClause(userId);
    final accMaps = await db.query(
      DatabaseTables.accounts,
      where: 'id = ? AND is_deleted = 0$ownerClause',
      whereArgs: [accountId, ..._ownerArgs(userId)],
      limit: 1,
    );
    if (accMaps.isEmpty) {
      throw const AccountValidationException('Account not found.');
    }
    final acc = Account.fromMap(accMaps.single);
    final rows = await db.rawQuery(
      '''
      SELECT
        COALESCE(SUM(CASE
          WHEN status != 'completed' THEN 0.0
          WHEN type IN ('income', 'refund', 'adjustment') AND source_account_id = ? THEN amount
          WHEN type IN ('expense', 'reversal') AND source_account_id = ? THEN -amount
          WHEN type = 'transfer' AND source_account_id = ? THEN -amount
          WHEN type = 'transfer' AND destination_account_id = ? THEN amount
          ELSE 0.0
        END), 0.0) AS ledger_delta,
        COUNT(*) AS active_tx_count
      FROM ${DatabaseTables.transactions}
      WHERE is_deleted = 0
        AND (source_account_id = ? OR destination_account_id = ?)
      ''',
      [accountId, accountId, accountId, accountId, accountId, accountId],
    );

    final adjRows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM ${DatabaseTables.accountAdjustments} WHERE account_id = ?',
      [accountId],
    );

    final rawDelta = (rows.first['ledger_delta'] as num?)?.toDouble() ?? 0.0;
    final ledgerDelta = AccountValidation.roundForCurrency(
      rawDelta,
      acc.currency,
    );
    final expected = AccountValidation.roundForCurrency(
      acc.openingBalance + ledgerDelta,
      acc.currency,
    );
    final stored = AccountValidation.roundForCurrency(
      acc.currentBalance,
      acc.currency,
    );
    final discrepancy = AccountValidation.roundForCurrency(
      stored - expected,
      acc.currency,
    );
    final isReconciled =
        AccountValidation.toMinorUnits(discrepancy, acc.currency) == 0;

    return AccountReconciliation(
      accountId: acc.id,
      currencyCode: acc.currency,
      openingBalance: acc.openingBalance,
      storedCurrentBalance: stored,
      ledgerDelta: ledgerDelta,
      expectedCurrentBalance: expected,
      discrepancy: discrepancy,
      isReconciled: isReconciled,
      activeTransactionCount:
          (rows.first['active_tx_count'] as num?)?.toInt() ?? 0,
      adjustmentCount: (adjRows.first['cnt'] as num?)?.toInt() ?? 0,
    );
  }

  /// Calculates per-currency and combined net worth metrics:
  /// Total Assets - Total Liabilities across active non-deleted accounts.
  Future<Map<String, double>> getNetWorthSummary({String? userId}) async {
    final accounts = await getAllAccounts(userId: userId);
    double totalAssets = 0.0;
    double totalLiabilities = 0.0;
    double totalBank = 0.0;
    double totalCash = 0.0;
    double totalInvestments = 0.0;

    for (final acc in accounts) {
      final bal = acc.currentBalance;
      if (acc.isCreditCard) {
        totalLiabilities += bal.abs();
      } else if (acc.isLoan) {
        if (acc.type.toLowerCase().contains('lent')) {
          totalAssets += bal.abs();
        } else {
          totalLiabilities += bal.abs();
        }
      } else {
        if (bal >= 0) {
          totalAssets += bal;
        } else {
          totalLiabilities += bal.abs();
        }
        final t = acc.type.toLowerCase();
        if (t.contains('cash')) {
          totalCash += bal > 0 ? bal : 0;
        } else if (t.contains('bank') ||
            t.contains('savings') ||
            t.contains('current') ||
            t.contains('salary') ||
            t.contains('debit') ||
            t.contains('upi') ||
            t.contains('wallet')) {
          totalBank += bal > 0 ? bal : 0;
        } else if (t.contains('fixed') ||
            t.contains('deposit') ||
            t.contains('investment')) {
          totalInvestments += bal > 0 ? bal : 0;
        }
      }
    }

    // Also include active investments from the investments table
    final db = await _dbManager.database;
    String invWhere = 'is_deleted = 0 AND status = ?';
    List<dynamic> invArgs = ['active'];

    if (userId != null) {
      if (userId == 'usr_demo_primary') {
        invWhere +=
            ' AND (account_id IN (SELECT id FROM ${DatabaseTables.accounts} WHERE user_id = ? OR user_id IS NULL) OR account_id IS NULL)';
        invArgs.add(userId);
      } else {
        invWhere +=
            ' AND (account_id IN (SELECT id FROM ${DatabaseTables.accounts} WHERE user_id = ?) OR account_id IS NULL)';
        invArgs.add(userId);
      }
    }

    final invMaps = await db.query(
      DatabaseTables.investments,
      where: invWhere,
      whereArgs: invArgs,
    );
    for (final inv in invMaps) {
      final curVal = (inv['current_value'] as num?)?.toDouble() ?? 0.0;
      totalAssets += curVal;
      totalInvestments += curVal;
    }

    // Also include active loans from the loans table
    String loanWhere = "l.status = 'active'";
    List<dynamic> loanArgs = [];

    if (userId != null) {
      if (userId == 'usr_demo_primary') {
        loanWhere +=
            ' AND (a.user_id = ? OR a.user_id IS NULL OR l.account_id IS NULL)';
        loanArgs.add(userId);
      } else {
        loanWhere +=
            ' AND (a.user_id = ? OR a.user_id IS NULL OR l.account_id IS NULL)';
        loanArgs.add(userId);
      }
    }

    final loanQuery =
        '''
      SELECT l.* FROM ${DatabaseTables.loans} l
      LEFT JOIN ${DatabaseTables.accounts} a ON l.account_id = a.id
      WHERE $loanWhere
    ''';

    final loanMaps = await db.rawQuery(
      loanQuery,
      loanArgs.isNotEmpty ? loanArgs : null,
    );
    for (final lMap in loanMaps) {
      final loanType = (lMap['loan_type'] as String?)?.toLowerCase() ?? '';
      final outBal = (lMap['outstanding_balance'] as num?)?.toDouble() ?? 0.0;
      if (loanType == 'borrowed') {
        totalLiabilities += outBal;
      } else if (loanType == 'lent') {
        totalAssets += outBal;
      }
    }

    return {
      'totalAssets': totalAssets,
      'totalLiabilities': totalLiabilities,
      'netWorth': totalAssets - totalLiabilities,
      'totalBank': totalBank,
      'totalCash': totalCash,
      'totalInvestments': totalInvestments,
    };
  }

  /// Adjusts an active account's balance to [newBalance] without deleting/altering
  /// original transactions. Inserts a completed ledger transaction ('adjustment' or
  /// 'reversal') plus an [account_adjustments] audit row atomically.
  Future<AccountAdjustment> adjustAccountBalance({
    required String accountId,
    required double newBalance,
    required String reason,
    DateTime? timestamp,
    String? userId,
  }) async {
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty || trimmedReason.length > 1000) {
      throw const AccountValidationException(
        'Adjustment reason must contain 1 to 1000 characters.',
      );
    }

    final db = await _dbManager.database;
    final now = timestamp ?? DateTime.now();
    final adjustmentId = _uuid.v4();
    final txId = _uuid.v4();

    return await db.transaction((txn) async {
      final ownerClause = _ownerClause(userId);
      final accRows = await txn.query(
        DatabaseTables.accounts,
        where: 'id = ? AND is_deleted = 0$ownerClause',
        whereArgs: [accountId, ..._ownerArgs(userId)],
        limit: 1,
      );
      if (accRows.isEmpty) {
        throw AccountValidationException(
          'Account with ID $accountId not found',
        );
      }
      final acc = Account.fromMap(accRows.first);
      final normalizedStatus = AccountValidation.normalizeStatus(acc.status);
      if (normalizedStatus != 'active') {
        throw AccountValidationException(
          'Balance adjustments require an active account (current status: $normalizedStatus).',
        );
      }

      final roundedTarget = AccountValidation.roundForCurrency(
        newBalance,
        acc.currency,
      );
      final prevBalance = AccountValidation.roundForCurrency(
        acc.currentBalance,
        acc.currency,
      );
      final diff = AccountValidation.roundForCurrency(
        roundedTarget - prevBalance,
        acc.currency,
      );
      final adjustmentType = diff >= 0 ? 'increase' : 'decrease';
      final absAmount = AccountValidation.roundForCurrency(
        diff.abs(),
        acc.currency,
      );

      if (AccountValidation.toMinorUnits(absAmount, acc.currency) == 0) {
        return AccountAdjustment(
          id: adjustmentId,
          accountId: accountId,
          previousBalance: prevBalance,
          newBalance: prevBalance,
          adjustmentAmount: 0.0,
          adjustmentType: 'increase',
          reason: trimmedReason,
          createdAt: now,
          transactionId: null,
        );
      }

      await txn.update(
        DatabaseTables.accounts,
        {'current_balance': roundedTarget},
        where: 'id = ?',
        whereArgs: [accountId],
      );

      final isPositive = diff >= 0;
      final ledgerTxType = isPositive ? 'adjustment' : 'reversal';
      final digits = AccountValidation.decimalDigitsForCurrency(acc.currency);
      final formattedDiff = isPositive
          ? '+${absAmount.toStringAsFixed(digits)}'
          : '-${absAmount.toStringAsFixed(digits)}';

      final txMap = {
        'id': txId,
        'source_account_id': accountId,
        'destination_account_id': null,
        'type': ledgerTxType,
        'category_id': null,
        'amount': absAmount,
        'date': now.toIso8601String(),
        'description': 'Balance Adjustment ($formattedDiff)',
        'payee_payer': 'Account Adjustment',
        'payment_method': 'adjustment',
        'reference_number': 'acc-adj:$adjustmentId',
        'status': 'completed',
        'is_recurring_instance_of': null,
        'notes':
            'Balance adjusted: $trimmedReason. Prior: $prevBalance, New: $roundedTarget',
        'is_reconciled': 1,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
        'is_deleted': 0,
      };
      await txn.insert(
        DatabaseTables.transactions,
        txMap,
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: acc.userId,
        entityType: 'transaction',
        entityId: txId,
        operation: 'create',
        payload: {
          'id': txId,
          'type': ledgerTxType,
          'sourceAccountId': accountId,
          'destinationAccountId': null,
          'categoryId': null,
          'amountDecimal': absAmount.toStringAsFixed(digits),
          'amountMinor': AccountValidation.toMinorUnits(
            absAmount,
            acc.currency,
          ),
          'currencyCode': acc.currency,
          'localDate': SyncOutboxRepository.localDate(now),
          'occurredAtUtc': now.toUtc().toIso8601String(),
          'timezoneId': 'UTC',
          'description': txMap['description'],
          'payeePayer': 'Account Adjustment',
          'paymentMethod': 'adjustment',
          'referenceNumber': 'acc-adj:$adjustmentId',
          'status': 'completed',
          'notes': txMap['notes'],
        },
      );

      final adjustment = AccountAdjustment(
        id: adjustmentId,
        accountId: accountId,
        previousBalance: prevBalance,
        newBalance: roundedTarget,
        adjustmentAmount: absAmount,
        adjustmentType: adjustmentType,
        reason: trimmedReason,
        createdAt: now,
        transactionId: txId,
      );
      await txn.insert(DatabaseTables.accountAdjustments, adjustment.toMap());

      await txn.insert(DatabaseTables.auditLogs, {
        'id': _uuid.v4(),
        'entity_type': 'ACCOUNT_ADJUSTMENT',
        'entity_id': adjustmentId,
        'action': 'CREATE',
        'previous_value_json': jsonEncode({'current_balance': prevBalance}),
        'new_value_json': jsonEncode(adjustment.toMap()),
        'timestamp': now.toIso8601String(),
      });

      return adjustment;
    });
  }

  Future<List<AccountAdjustment>> getAccountAdjustments(
    String accountId, {
    String? userId,
  }) async {
    final db = await _dbManager.database;
    final account = await getAccountById(
      accountId,
      userId: userId,
      includeDeleted: false,
    );
    if (account == null) {
      throw const AccountValidationException('Account not found.');
    }
    final maps = await db.query(
      DatabaseTables.accountAdjustments,
      where: 'account_id = ?',
      whereArgs: [accountId],
      orderBy: 'created_at DESC',
    );
    return maps.map((m) => AccountAdjustment.fromMap(m)).toList();
  }

  String _ownerClause(String? userId) {
    if (userId == null) return '';
    return userId == 'usr_demo_primary'
        ? ' AND (user_id = ? OR user_id IS NULL)'
        : ' AND user_id = ?';
  }

  List<Object?> _ownerArgs(String? userId) =>
      userId == null ? const [] : [userId];

  Future<List<AccountAdjustment>> getAllAdjustments() async {
    final db = await _dbManager.database;
    final maps = await db.query(
      DatabaseTables.accountAdjustments,
      orderBy: 'created_at DESC',
    );
    return maps.map((m) => AccountAdjustment.fromMap(m)).toList();
  }

  /// Returns per-account sync status badges ('local_only', 'pending', 'retry',
  /// 'blocked', 'conflict', 'synced') by inspecting local SQLite sync tables.
  Future<Map<String, String>> getAccountSyncStatuses({String? userId}) async {
    final db = await _dbManager.database;
    final effectiveUserId = userId ?? 'usr_demo_primary';

    final linkRows = await db.query(
      'sync_account_links',
      columns: ['local_owner_id'],
      where: 'local_owner_id = ?',
      whereArgs: [effectiveUserId],
      limit: 1,
    );
    if (linkRows.isEmpty) {
      return const {};
    }

    final result = <String, String>{};

    final stateRows = await db.query(
      'sync_state',
      columns: ['entity_id', 'server_revision'],
      where: "owner_id = ? AND entity_type = 'account'",
      whereArgs: [effectiveUserId],
    );
    for (final row in stateRows) {
      final entityId = row['entity_id'] as String?;
      final rev = (row['server_revision'] as num?)?.toInt() ?? 0;
      if (entityId != null && rev > 0) {
        result[entityId] = 'synced';
      }
    }

    final outboxRows = await db.query(
      'sync_outbox',
      columns: ['entity_id', 'status'],
      where:
          "owner_id = ? AND entity_type = 'account' AND status != 'acknowledged'",
      whereArgs: [effectiveUserId],
      orderBy: 'rowid ASC',
    );
    for (final row in outboxRows) {
      final entityId = row['entity_id'] as String?;
      final status = row['status'] as String?;
      if (entityId != null && status != null) {
        result[entityId] = status;
      }
    }

    final conflictRows = await db.query(
      'sync_conflicts',
      columns: ['entity_id'],
      where: "owner_id = ? AND entity_type = 'account' AND status = 'open'",
      whereArgs: [effectiveUserId],
    );
    for (final row in conflictRows) {
      final entityId = row['entity_id'] as String?;
      if (entityId != null) {
        result[entityId] = 'conflict';
      }
    }

    return result;
  }

  Account _validateForCreate(Account account) {
    final name = AccountValidation.validateName(account.name);
    final type = AccountValidation.canonicalizeType(account.type);
    final currency = AccountValidation.validateCurrencyCode(account.currency);
    final status = AccountValidation.normalizeStatus(account.status);
    final institution = AccountValidation.validateOptionalText(
      account.institution,
      AccountValidation.maxInstitutionLength,
      'Institution',
    );
    final maskedReference = AccountValidation.validateOptionalText(
      account.maskedReference,
      AccountValidation.maxReferenceLength,
      'Masked reference',
    );
    final opening = AccountValidation.roundForCurrency(
      account.openingBalance,
      currency,
    );
    final current = AccountValidation.roundForCurrency(
      account.currentBalance,
      currency,
    );
    final creditLimit = AccountValidation.validateCreditLimit(
      account.creditLimit,
      currency,
    );
    final interestRate = AccountValidation.validateInterestRate(
      account.interestRate,
    );

    return account.copyWith(
      name: name,
      type: type,
      currency: currency,
      status: status,
      institution: institution,
      maskedReference: maskedReference,
      openingBalance: opening,
      currentBalance: current,
      creditLimit: creditLimit,
      interestRate: interestRate,
      notes: account.notes?.trim().isEmpty == true
          ? null
          : account.notes?.trim(),
    );
  }

  Account _validateForUpdate(Account incoming, Account existing, String token) {
    final incomingCurrency = AccountValidation.validateCurrencyCode(
      incoming.currency,
    );
    if (incomingCurrency != existing.currency.toUpperCase()) {
      throw const AccountValidationException(
        'Account currency is immutable after creation.',
      );
    }
    if (AccountValidation.toMinorUnits(
          incoming.openingBalance,
          existing.currency,
        ) !=
        AccountValidation.toMinorUnits(
          existing.openingBalance,
          existing.currency,
        )) {
      throw const AccountValidationException(
        'Opening balance is immutable after creation.',
      );
    }
    if (AccountValidation.toMinorUnits(
          incoming.currentBalance,
          existing.currency,
        ) !=
        AccountValidation.toMinorUnits(
          existing.currentBalance,
          existing.currency,
        )) {
      throw const AccountValidationException(
        'Current balance cannot be edited directly; record a transaction or balance adjustment instead.',
      );
    }

    final name = AccountValidation.validateName(incoming.name);
    final type = AccountValidation.canonicalizeType(incoming.type);
    final status = AccountValidation.normalizeStatus(incoming.status);
    final institution = AccountValidation.validateOptionalText(
      incoming.institution,
      AccountValidation.maxInstitutionLength,
      'Institution',
    );
    final maskedReference = AccountValidation.validateOptionalText(
      incoming.maskedReference,
      AccountValidation.maxReferenceLength,
      'Masked reference',
    );
    final creditLimit = AccountValidation.validateCreditLimit(
      incoming.creditLimit,
      existing.currency,
    );
    final interestRate = AccountValidation.validateInterestRate(
      incoming.interestRate,
    );

    return Account(
      id: existing.id,
      userId: existing.userId ?? incoming.userId,
      accountToken: token,
      name: name,
      type: type,
      institution: institution,
      maskedReference: maskedReference,
      openingBalance: existing.openingBalance,
      currentBalance: existing.currentBalance,
      currency: existing.currency,
      status: status,
      creditLimit: creditLimit,
      interestRate: interestRate,
      openedAt: incoming.openedAt ?? existing.openedAt,
      notes: incoming.notes?.trim().isEmpty == true
          ? null
          : incoming.notes?.trim(),
      isDeleted: existing.isDeleted,
    );
  }

  Map<String, Object?> _accountSyncPayload(Account account) {
    final digits = AccountValidation.decimalDigitsForCurrency(account.currency);
    final canonicalType = AccountValidation.canonicalizeType(account.type);
    final normalizedStatus = AccountValidation.normalizeStatus(account.status);
    return {
      'id': account.id,
      'name': account.name,
      'type': canonicalType,
      'currencyCode': account.currency,
      'openingBalanceDecimal': account.openingBalance.toStringAsFixed(digits),
      'currentBalanceDecimal': account.currentBalance.toStringAsFixed(digits),
      'openingBalanceMinor': AccountValidation.toMinorUnits(
        account.openingBalance,
        account.currency,
      ),
      'status': normalizedStatus,
      'creditLimitMinor': AccountValidation.toMinorUnits(
        account.creditLimit,
        account.currency,
      ),
      'interestRate': account.interestRate,
      if (account.institution != null) 'institution': account.institution,
      if (account.maskedReference != null)
        'maskedReference': account.maskedReference,
      if (account.openedAt != null)
        'openedAt': account.openedAt!.toIso8601String().substring(0, 10),
      if (account.notes != null) 'notes': account.notes,
    };
  }
}
