import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../models/budget.dart';
import '../../../transactions/data/models/transaction.dart';
import '../../../../core/sync/sync_outbox_repository.dart';
import '../../../../core/utils/currency_amount.dart';

class BudgetRepository {
  final AppDatabase _dbManager;
  final SyncOutboxRepository _syncOutbox;
  final _uuid = const Uuid();

  BudgetRepository([
    AppDatabase? dbManager,
    SyncOutboxRepository? syncOutboxRepository,
  ]) : _dbManager = dbManager ?? AppDatabase.instance,
       _syncOutbox = syncOutboxRepository ?? const SyncOutboxRepository();

  static int currencyExponent(String code) {
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(code)) {
      throw ArgumentError.value(
        code,
        'code',
        'Expected an uppercase ISO currency code',
      );
    }
    const zeroDecimal = {
      'BIF',
      'CLP',
      'DJF',
      'GNF',
      'ISK',
      'JPY',
      'KMF',
      'KRW',
      'PYG',
      'RWF',
      'UGX',
      'VND',
      'VUV',
      'XAF',
      'XOF',
      'XPF',
    };
    const threeDecimal = {'BHD', 'IQD', 'JOD', 'KWD', 'LYD', 'OMR', 'TND'};
    if (zeroDecimal.contains(code)) return 0;
    if (threeDecimal.contains(code)) return 3;
    return 2;
  }

  Future<void> resolveLegacyBudget({
    required String budgetId,
    required String currencyCode,
    String? accountId,
  }) async {
    final db = await _dbManager.database;
    final exponent = currencyExponent(currencyCode);
    await db.transaction((txn) async {
      final rows = await txn.query(
        DatabaseTables.budgets,
        where:
            "id = ? AND sync_status = 'legacy_unresolved' AND is_deleted = 0",
        whereArgs: [budgetId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Budget is no longer unresolved or is unavailable');
      }
      final row = rows.single;
      final scope = row['scope'] as String? ?? 'category';
      if (scope == 'account' &&
          (accountId == null || accountId.trim().isEmpty)) {
        throw ArgumentError(
          'Account-scoped budgets require a selected account',
        );
      }
      if (scope != 'account' && accountId != null) {
        throw ArgumentError(
          'Only account-scoped budgets can be linked to an account',
        );
      }
      if (accountId != null) {
        final account = await txn.query(
          DatabaseTables.accounts,
          columns: ['currency', 'is_deleted'],
          where: 'id = ?',
          whereArgs: [accountId],
          limit: 1,
        );
        if (account.isEmpty || account.single['is_deleted'] == 1) {
          throw ArgumentError('Select an active account');
        }
        if (account.single['currency'] != currencyCode) {
          throw ArgumentError(
            'Budget currency must match the selected account',
          );
        }
      }
      final originalAmount = (row['amount_limit'] as num).toDouble();
      if (!originalAmount.isFinite || originalAmount <= 0) {
        throw ArgumentError(
          'Legacy budget amount must be a positive finite value',
        );
      }
      final multiplier = List<int>.filled(
        exponent,
        10,
      ).fold<int>(1, (value, digit) => value * digit);
      final minorAmount = (originalAmount * multiplier).round();
      if (minorAmount <= 0) {
        throw ArgumentError('Converted amount must be positive');
      }
      final updated = await txn.update(
        DatabaseTables.budgets,
        {
          'currency_code': currencyCode,
          'account_id': accountId,
          'amount_limit_minor': minorAmount,
          'sync_status': 'local_only',
        },
        where: "id = ? AND sync_status = 'legacy_unresolved'",
        whereArgs: [budgetId],
      );
      if (updated != 1) throw StateError('Budget resolution did not persist');
    });
  }

  /// Retrieves all active budgets overlapping with the specified month,
  /// along with their dynamically calculated spent amounts.
  Future<List<Budget>> getBudgetsForMonth(DateTime month) async {
    final startOfMonth = DateTime(month.year, month.month, 1);
    final endOfMonth = DateTime(month.year, month.month + 1, 0, 23, 59, 59);
    return getBudgetsForPeriod(startOfMonth, endOfMonth);
  }

  /// Retrieves all active budgets overlapping with the given period date range
  Future<List<Budget>> getBudgetsForPeriod(DateTime start, DateTime end) async {
    final db = await _dbManager.database;

    final query =
        '''
      SELECT 
        b.*,
        c.name AS category_name,
        c.icon AS category_icon,
        c.color AS category_color,
        COALESCE(
          (
            SELECT SUM(t.amount) 
            FROM ${DatabaseTables.transactions} t 
            INNER JOIN ${DatabaseTables.accounts} sa ON t.source_account_id = sa.id AND sa.is_deleted = 0
            WHERE t.is_deleted = 0 
              AND t.type = 'expense'
              AND t.status = 'completed'
              AND b.sync_status != 'legacy_unresolved'
              AND b.currency_code IS NOT NULL AND sa.currency = b.currency_code
              AND (
                (b.scope = 'category' AND t.category_id = b.category_id)
                OR (b.scope = 'account' AND t.source_account_id = b.account_id)
                OR (b.scope = 'overall')
              )
              AND t.date >= b.start_date 
              AND t.date <= b.end_date
          ), 0.0
        ) AS spent_amount
      FROM ${DatabaseTables.budgets} b
      LEFT JOIN ${DatabaseTables.categories} c ON b.category_id = c.id
      WHERE b.is_deleted = 0
        AND b.start_date <= ? AND b.end_date >= ?
      ORDER BY b.amount_limit DESC
    ''';

    final rows = await db.rawQuery(query, [
      end.toIso8601String(),
      start.toIso8601String(),
    ]);
    return rows.map((r) {
      final spent = (r['spent_amount'] as num?)?.toDouble() ?? 0.0;
      return Budget.fromMap(r, spent: spent);
    }).toList();
  }

  /// Retrieves individual expense transactions associated with this budget's category and date range
  Future<List<TransactionModel>> getTransactionsForBudget(Budget budget) async {
    if (budget.syncStatus == BudgetSyncStatus.legacyUnresolved ||
        budget.currencyCode == null) {
      return [];
    }
    final db = await _dbManager.database;
    final List<dynamic> args = [budget.currencyCode];

    String categoryClause = '';
    if (budget.scope == 'category' && budget.categoryId != null) {
      categoryClause = 'AND t.category_id = ?';
      args.add(budget.categoryId);
    }
    var scopeClause = '';
    if (budget.scope == 'account') {
      scopeClause = 'AND t.source_account_id = ?';
      args.add(budget.accountId);
    }
    args.addAll([
      budget.startDate.toIso8601String(),
      budget.endDate.toIso8601String(),
    ]);

    final query =
        '''
      SELECT 
        t.*,
        sa.name AS source_account_name,
        da.name AS destination_account_name,
        c.name AS category_name,
        c.icon AS category_icon,
        c.color AS category_color
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} sa ON t.source_account_id = sa.id AND sa.is_deleted = 0
      LEFT JOIN ${DatabaseTables.accounts} da ON t.destination_account_id = da.id
      LEFT JOIN ${DatabaseTables.categories} c ON t.category_id = c.id
      WHERE t.is_deleted = 0 
        AND t.type = 'expense'
        AND t.status = 'completed'
        AND sa.currency = ?
        $scopeClause
        $categoryClause
        AND t.date >= ? 
        AND t.date <= ?
      ORDER BY t.date DESC
    ''';

    final rows = await db.rawQuery(query, args);
    return rows.map((r) => TransactionModel.fromMap(r)).toList();
  }

  /// Retrieves historical budget records for the same category/name across previous periods
  Future<List<Budget>> getBudgetHistory(Budget budget) async {
    final db = await _dbManager.database;
    final List<dynamic> args = [];
    String matchClause;

    if (budget.scope == 'category' && budget.categoryId != null) {
      matchClause =
          '(b.category_id = ? OR (b.name IS NOT NULL AND b.name = ?))';
      args.add(budget.categoryId);
      args.add(budget.name ?? '');
    } else {
      matchClause =
          "(b.scope = 'overall' OR (b.name IS NOT NULL AND b.name = ?))";
      args.add(budget.name ?? 'Overall Budget');
    }

    final query =
        '''
      SELECT 
        b.*,
        c.name AS category_name,
        c.icon AS category_icon,
        c.color AS category_color,
        COALESCE(
          (
            SELECT SUM(t.amount) 
            FROM ${DatabaseTables.transactions} t
            INNER JOIN ${DatabaseTables.accounts} sa ON t.source_account_id = sa.id
            WHERE t.is_deleted = 0
              AND t.type = 'expense'
              AND t.status = 'completed'
              AND b.sync_status != 'legacy_unresolved'
              AND b.currency_code IS NOT NULL AND sa.currency = b.currency_code
              AND (
                (b.scope = 'category' AND t.category_id = b.category_id)
                OR (b.scope = 'account' AND t.source_account_id = b.account_id)
                OR (b.scope = 'overall')
              )
              AND (b.scope != 'account' OR t.source_account_id = b.account_id)
              AND t.date >= b.start_date 
              AND t.date <= b.end_date
          ), 0.0
        ) AS spent_amount
      FROM ${DatabaseTables.budgets} b
      LEFT JOIN ${DatabaseTables.categories} c ON b.category_id = c.id
      WHERE b.is_deleted = 0
        AND $matchClause
      ORDER BY b.start_date DESC
    ''';

    final rows = await db.rawQuery(query, args);
    return rows.map((r) {
      final spent = (r['spent_amount'] as num?)?.toDouble() ?? 0.0;
      return Budget.fromMap(r, spent: spent);
    }).toList();
  }

  /// Retrieves all historical budgets across all categories, ordered by period
  Future<List<Budget>> getAllBudgetHistory() async {
    final db = await _dbManager.database;
    final query =
        '''
      SELECT 
        b.*,
        c.name AS category_name,
        c.icon AS category_icon,
        c.color AS category_color,
        COALESCE(
          (
            SELECT SUM(t.amount) 
            FROM ${DatabaseTables.transactions} t
            INNER JOIN ${DatabaseTables.accounts} sa ON t.source_account_id = sa.id
            WHERE t.is_deleted = 0
              AND t.type = 'expense'
              AND t.status = 'completed'
              AND b.sync_status != 'legacy_unresolved'
              AND b.currency_code IS NOT NULL AND sa.currency = b.currency_code
              AND (
                (b.scope = 'category' AND t.category_id = b.category_id)
                OR (b.scope = 'account' AND t.source_account_id = b.account_id)
                OR (b.scope = 'overall')
              )
              AND (b.scope != 'account' OR t.source_account_id = b.account_id)
              AND t.date >= b.start_date 
              AND t.date <= b.end_date
          ), 0.0
        ) AS spent_amount
      FROM ${DatabaseTables.budgets} b
      LEFT JOIN ${DatabaseTables.categories} c ON b.category_id = c.id
      WHERE b.is_deleted = 0
      ORDER BY b.start_date DESC, b.amount_limit DESC
    ''';
    final rows = await db.rawQuery(query);
    return rows.map((r) {
      final spent = (r['spent_amount'] as num?)?.toDouble() ?? 0.0;
      return Budget.fromMap(r, spent: spent);
    }).toList();
  }

  /// Automatically rolls forward recurring weekly, monthly, and yearly budgets into the target month/period
  /// without modifying past periods.
  Future<int> checkAndRenewRecurringBudgets(DateTime targetMonth) async {
    final db = await _dbManager.database;
    final targetMonthEnd = DateTime(
      targetMonth.year,
      targetMonth.month + 1,
      0,
      23,
      59,
      59,
    );
    return db.transaction((txn) async {
      final recurringRows = await txn.query(
        DatabaseTables.budgets,
        where:
            "is_recurring = 1 AND is_deleted = 0 AND sync_status != 'legacy_unresolved'",
      );
      var createdCount = 0;
      for (final row in recurringRows) {
        final periodType = (row['period_type'] as String?) ?? 'monthly';
        final categoryId = row['category_id'] as String?;
        final accountId = row['account_id'] as String?;
        final currencyCode = row['currency_code'] as String?;
        final scope = (row['scope'] as String?) ?? 'category';
        final name = row['name'] as String?;
        final limit = (row['amount_limit'] as num).toDouble();
        final startDate = DateTime.parse(row['start_date'] as String);
        final occurrenceCutoff = periodType == 'weekly'
            ? DateTime(
                targetMonth.year,
                targetMonth.month,
                targetMonth.day,
                23,
                59,
                59,
              )
            : targetMonthEnd;

        DateTime nextStart;
        if (periodType == 'monthly') {
          nextStart = DateTime(startDate.year, startDate.month + 1, 1);
        } else if (periodType == 'yearly') {
          nextStart = DateTime(startDate.year + 1, 1, 1);
        } else if (periodType == 'weekly') {
          final currentWeekStart = DateTime(
            startDate.year,
            startDate.month,
            startDate.day,
          ).subtract(Duration(days: startDate.weekday - 1));
          nextStart = currentWeekStart.add(const Duration(days: 7));
        } else {
          continue;
        }
        while (nextStart.isBefore(occurrenceCutoff) ||
            nextStart.isAtSameMomentAs(occurrenceCutoff)) {
          final newStart = periodType == 'weekly'
              ? nextStart
              : periodType == 'monthly'
              ? DateTime(nextStart.year, nextStart.month, 1)
              : DateTime(nextStart.year, 1, 1);
          final newEnd = periodType == 'weekly'
              ? newStart.add(
                  const Duration(days: 6, hours: 23, minutes: 59, seconds: 59),
                )
              : periodType == 'monthly'
              ? DateTime(newStart.year, newStart.month + 1, 0, 23, 59, 59)
              : DateTime(newStart.year, 12, 31, 23, 59, 59);
          if (newStart.isAfter(occurrenceCutoff)) break;
          final existing = await txn.query(
            DatabaseTables.budgets,
            where:
                'is_deleted = 0 AND start_date = ? AND end_date = ? AND '
                '${categoryId == null ? 'category_id IS NULL' : 'category_id = ?'} AND '
                '${accountId == null ? 'account_id IS NULL' : 'account_id = ?'} AND '
                '${currencyCode == null ? 'currency_code IS NULL' : 'currency_code = ?'} AND scope = ?',
            whereArgs: [
              newStart.toIso8601String(),
              newEnd.toIso8601String(),
              ?categoryId,
              ?accountId,
              ?currencyCode,
              scope,
            ],
            limit: 1,
          );
          if (existing.isEmpty) {
            final newBudget = Budget(
              id: _uuid.v4(),
              ownerId: row['owner_id'] as String?,
              name: name,
              categoryId: categoryId,
              accountId: accountId,
              currencyCode: currencyCode,
              amountLimitMinor: (row['amount_limit_minor'] as num?)?.toInt(),
              syncStatus: BudgetSyncStatus.localOnly,
              scope: scope,
              periodType: periodType,
              amountLimit: limit,
              startDate: newStart,
              endDate: newEnd,
              isRecurring: true,
            );
            await txn.insert(DatabaseTables.budgets, newBudget.toMap());
            createdCount++;
          }
          nextStart = periodType == 'weekly'
              ? nextStart.add(const Duration(days: 7))
              : periodType == 'monthly'
              ? DateTime(nextStart.year, nextStart.month + 1, 1)
              : DateTime(nextStart.year + 1, 1, 1);
        }
      }
      return createdCount;
    });
  }

  Map<String, Object?> _budgetSyncPayload(Budget budget) => {
    'name': budget.name,
    'scope': budget.scope,
    'periodType': budget.periodType,
    'categoryId': budget.categoryId,
    'accountId': budget.accountId,
    'amountLimitMinor':
        budget.amountLimitMinor ??
        (budget.currencyCode == null
            ? null
            : _minorAmount(budget.amountLimit, budget.currencyCode!)),
    'currencyCode': budget.currencyCode,
    'startDate': budget.startDate.toIso8601String().substring(0, 10),
    'endDate': budget.endDate.toIso8601String().substring(0, 10),
    'recurring': budget.isRecurring,
  };

  int _minorAmount(double amount, String currencyCode) {
    return CurrencyAmount.toMinorUnits(amount, currencyCode);
  }

  Future<void> createBudget(Budget budget) async {
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      await txn.insert(
        DatabaseTables.budgets,
        budget.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      if (budget.syncStatus != BudgetSyncStatus.legacyUnresolved) {
        await _syncOutbox.enqueueLinkedMutation(
          transaction: txn,
          localOwnerId: budget.ownerId,
          entityType: 'budget',
          entityId: budget.id,
          operation: 'create',
          payload: _budgetSyncPayload(budget),
        );
      }
    });
  }

  Future<void> updateBudget(Budget budget) async {
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      await txn.update(
        DatabaseTables.budgets,
        budget.toMap(),
        where: 'id = ?',
        whereArgs: [budget.id],
      );
      if (budget.syncStatus != BudgetSyncStatus.legacyUnresolved) {
        await _syncOutbox.enqueueLinkedMutation(
          transaction: txn,
          localOwnerId: budget.ownerId,
          entityType: 'budget',
          entityId: budget.id,
          operation: 'update',
          payload: _budgetSyncPayload(budget),
        );
      }
    });
  }

  Future<void> deleteBudget(String id) async {
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        DatabaseTables.budgets,
        columns: ['owner_id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      await txn.update(
        DatabaseTables.budgets,
        {'is_deleted': 1, 'sync_status': 'local_only'},
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isNotEmpty) {
        await _syncOutbox.enqueueLinkedMutation(
          transaction: txn,
          localOwnerId: rows.single['owner_id'] as String?,
          entityType: 'budget',
          entityId: id,
          operation: 'delete',
          payload: {'id': id},
        );
      }
    });
  }

  /// Batch upserts category budgets for a specific month
  Future<void> batchSetBudgets(List<Budget> budgets) async {
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      for (final b in budgets) {
        if (b.categoryId == null) continue;
        final existing = await txn.query(
          DatabaseTables.budgets,
          where: 'category_id = ? AND start_date = ? AND is_deleted = 0',
          whereArgs: [b.categoryId, b.startDate.toIso8601String()],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          await txn.update(
            DatabaseTables.budgets,
            {
              'amount_limit': b.amountLimit,
              'name': b.name,
              'is_recurring': b.isRecurring ? 1 : 0,
            },
            where: 'id = ?',
            whereArgs: [existing.first['id']],
          );
        } else {
          await txn.insert(
            DatabaseTables.budgets,
            b.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
    });
  }
}
