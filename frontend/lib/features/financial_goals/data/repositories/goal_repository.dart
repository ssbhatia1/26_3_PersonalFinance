import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../models/financial_goal.dart';
import '../../../transactions/data/models/transaction.dart';
import '../../../transactions/data/repositories/transaction_repository.dart';
import '../../../../core/sync/sync_outbox_repository.dart';
import '../../../../core/utils/currency_amount.dart';

class GoalRepository {
  final AppDatabase _dbManager;
  final TransactionRepository _txRepo;
  final SyncOutboxRepository _syncOutbox;
  final _uuid = const Uuid();

  GoalRepository([
    AppDatabase? dbManager,
    TransactionRepository? txRepo,
    SyncOutboxRepository? syncOutbox,
  ]) : _dbManager = dbManager ?? AppDatabase.instance,
       _txRepo = txRepo ?? TransactionRepository(dbManager),
       _syncOutbox = syncOutbox ?? const SyncOutboxRepository();

  Future<List<FinancialGoal>> getAllGoals({String? userId}) async {
    final db = await _dbManager.database;
    String whereClause = '';
    List<dynamic>? whereArgs;

    if (userId != null) {
      whereClause =
          'WHERE (a.user_id = ? OR a.user_id IS NULL OR g.linked_account_id IS NULL)';
      whereArgs = [userId];
    }

    final query =
        '''
      SELECT 
        g.*,
        a.name AS linked_account_name
      FROM ${DatabaseTables.financialGoals} g
      LEFT JOIN ${DatabaseTables.accounts} a ON g.linked_account_id = a.id
      $whereClause
      ORDER BY g.target_date ASC
    ''';

    final rows = await db.rawQuery(query, whereArgs);
    return rows.map((r) => FinancialGoal.fromMap(r)).toList();
  }

  Future<void> createGoal(FinancialGoal goal, {String? ownerId}) async {
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      await txn.insert(
        DatabaseTables.financialGoals,
        goal.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      if (ownerId != null) {
        String currency = 'INR';
        if (goal.linkedAccountId != null) {
          final accounts = await txn.query(
            DatabaseTables.accounts,
            columns: ['currency'],
            where: 'id = ?',
            whereArgs: [goal.linkedAccountId],
            limit: 1,
          );
          if (accounts.isNotEmpty) {
            currency = accounts.single['currency'] as String? ?? currency;
          }
        }
        await _syncOutbox.enqueueLinkedMutation(
          transaction: txn,
          localOwnerId: ownerId,
          entityType: 'financial_goal',
          entityId: goal.id,
          operation: 'create',
          payload: {
            'name': goal.name,
            'targetMinor': CurrencyAmount.toMinorUnits(
              goal.targetAmount,
              currency,
            ),
            'currentMinor': CurrencyAmount.toMinorUnits(
              goal.currentAmount,
              currency,
            ),
            'currencyCode': currency,
            'targetDate': goal.targetDate.toIso8601String().substring(0, 10),
            'linkedAccountId': goal.linkedAccountId,
            'icon': goal.icon,
            'completed': goal.isCompleted,
          },
        );
      }
    });
  }

  Future<void> updateGoal(FinancialGoal goal, {String? ownerId}) async {
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      await txn.update(
        DatabaseTables.financialGoals,
        goal.toMap(),
        where: 'id = ?',
        whereArgs: [goal.id],
      );
      if (ownerId != null) {
        String currency = 'INR';
        if (goal.linkedAccountId != null) {
          final accounts = await txn.query(
            DatabaseTables.accounts,
            columns: ['currency'],
            where: 'id = ?',
            whereArgs: [goal.linkedAccountId],
            limit: 1,
          );
          if (accounts.isNotEmpty) {
            currency = accounts.single['currency'] as String? ?? currency;
          }
        }
        await _syncOutbox.enqueueLinkedMutation(
          transaction: txn,
          localOwnerId: ownerId,
          entityType: 'financial_goal',
          entityId: goal.id,
          operation: 'update',
          payload: {
            'name': goal.name,
            'targetMinor': CurrencyAmount.toMinorUnits(
              goal.targetAmount,
              currency,
            ),
            'currentMinor': CurrencyAmount.toMinorUnits(
              goal.currentAmount,
              currency,
            ),
            'currencyCode': currency,
            'targetDate': goal.targetDate.toIso8601String().substring(0, 10),
            'linkedAccountId': goal.linkedAccountId,
            'icon': goal.icon,
            'completed': goal.isCompleted,
          },
        );
      }
    });
  }

  Future<void> contributeToGoal(
    String goalId,
    double addAmount, {
    String? fundingAccountId,
    String? goalAccountId,
  }) async {
    if (addAmount < 0 || !addAmount.isFinite) {
      throw ArgumentError('Contribution amount must be non-negative.');
    }
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      final maps = await txn.query(
        DatabaseTables.financialGoals,
        where: 'id = ?',
        whereArgs: [goalId],
        limit: 1,
      );
      if (maps.isEmpty) return;

      final goal = FinancialGoal.fromMap(maps.first);
      final newCurrent = goal.currentAmount + addAmount;
      final isDone = newCurrent >= goal.targetAmount;

      // Record funding ledger transaction inside the same SQLite transaction
      // before/alongside the goal update so any account or validation error
      // rolls back the entire contribution atomically.
      if (fundingAccountId != null &&
          fundingAccountId.isNotEmpty &&
          addAmount > 0) {
        final accRows = await txn.query(
          DatabaseTables.accounts,
          columns: ['id'],
          where: 'id = ? AND is_deleted = 0',
          whereArgs: [fundingAccountId],
          limit: 1,
        );
        if (accRows.isEmpty) {
          throw StateError('Funding account $fundingAccountId was not found.');
        }

        final now = DateTime.now();
        final targetGoalAccount = goalAccountId ?? goal.linkedAccountId;
        if (targetGoalAccount != null &&
            targetGoalAccount.isNotEmpty &&
            targetGoalAccount != fundingAccountId) {
          final targetRows = await txn.query(
            DatabaseTables.accounts,
            columns: ['id'],
            where: 'id = ? AND is_deleted = 0',
            whereArgs: [targetGoalAccount],
            limit: 1,
          );
          if (targetRows.isEmpty) {
            throw StateError(
              'Destination goal account $targetGoalAccount was not found.',
            );
          }
          await _txRepo.createTransactionInTransaction(
            txn,
            TransactionModel(
              id: _uuid.v4(),
              sourceAccountId: fundingAccountId,
              destinationAccountId: targetGoalAccount,
              type: 'transfer',
              amount: addAmount,
              date: now,
              description: 'Goal Transfer: ${goal.name}',
              payeePayer: goal.name,
              paymentMethod: 'Account Transfer',
              notes: 'Goal savings contribution to ${goal.name}',
              createdAt: now,
              updatedAt: now,
            ),
          );
        } else {
          await _txRepo.createTransactionInTransaction(
            txn,
            TransactionModel(
              id: _uuid.v4(),
              sourceAccountId: fundingAccountId,
              type: 'expense',
              amount: addAmount,
              date: now,
              description: 'Goal Contribution: ${goal.name}',
              payeePayer: goal.name,
              paymentMethod: 'Bank / Wallet',
              notes: 'Contribution towards goal ${goal.name}',
              createdAt: now,
              updatedAt: now,
            ),
          );
        }
      }

      await txn.update(
        DatabaseTables.financialGoals,
        {'current_amount': newCurrent, 'is_completed': isDone ? 1 : 0},
        where: 'id = ?',
        whereArgs: [goalId],
      );
    });
  }

  Future<void> withdrawFromGoal(
    String goalId,
    double withdrawAmount, {
    String? receivingAccountId,
  }) async {
    if (withdrawAmount < 0 || !withdrawAmount.isFinite) {
      throw ArgumentError('Withdrawal amount must be non-negative.');
    }
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      final maps = await txn.query(
        DatabaseTables.financialGoals,
        where: 'id = ?',
        whereArgs: [goalId],
        limit: 1,
      );
      if (maps.isEmpty) return;

      final goal = FinancialGoal.fromMap(maps.first);
      final newCurrent = (goal.currentAmount - withdrawAmount).clamp(
        0.0,
        double.infinity,
      );
      final isDone = newCurrent >= goal.targetAmount;

      if (receivingAccountId != null &&
          receivingAccountId.isNotEmpty &&
          withdrawAmount > 0) {
        final accRows = await txn.query(
          DatabaseTables.accounts,
          columns: ['id'],
          where: 'id = ? AND is_deleted = 0',
          whereArgs: [receivingAccountId],
          limit: 1,
        );
        if (accRows.isEmpty) {
          throw StateError(
            'Receiving account $receivingAccountId was not found.',
          );
        }

        final now = DateTime.now();
        final targetGoalAccount = goal.linkedAccountId;
        if (targetGoalAccount != null &&
            targetGoalAccount.isNotEmpty &&
            targetGoalAccount != receivingAccountId) {
          final targetRows = await txn.query(
            DatabaseTables.accounts,
            columns: ['id'],
            where: 'id = ? AND is_deleted = 0',
            whereArgs: [targetGoalAccount],
            limit: 1,
          );
          if (targetRows.isEmpty) {
            throw StateError(
              'Source goal account $targetGoalAccount was not found.',
            );
          }
          await _txRepo.createTransactionInTransaction(
            txn,
            TransactionModel(
              id: _uuid.v4(),
              sourceAccountId: targetGoalAccount,
              destinationAccountId: receivingAccountId,
              type: 'transfer',
              amount: withdrawAmount,
              date: now,
              description: 'Goal Withdrawal: ${goal.name}',
              payeePayer: goal.name,
              paymentMethod: 'Account Transfer',
              notes: 'Withdrawal from goal ${goal.name}',
              createdAt: now,
              updatedAt: now,
            ),
          );
        } else {
          await _txRepo.createTransactionInTransaction(
            txn,
            TransactionModel(
              id: _uuid.v4(),
              sourceAccountId: receivingAccountId,
              type: 'income',
              amount: withdrawAmount,
              date: now,
              description: 'Goal Withdrawal: ${goal.name}',
              payeePayer: goal.name,
              paymentMethod: 'Bank / Wallet',
              notes: 'Withdrawal from goal ${goal.name}',
              createdAt: now,
              updatedAt: now,
            ),
          );
        }
      }

      await txn.update(
        DatabaseTables.financialGoals,
        {'current_amount': newCurrent, 'is_completed': isDone ? 1 : 0},
        where: 'id = ?',
        whereArgs: [goalId],
      );
    });
  }

  Future<void> deleteGoal(String id, {String? ownerId}) async {
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      await txn.delete(
        DatabaseTables.financialGoals,
        where: 'id = ?',
        whereArgs: [id],
      );
      if (ownerId != null) {
        await _syncOutbox.enqueueLinkedMutation(
          transaction: txn,
          localOwnerId: ownerId,
          entityType: 'financial_goal',
          entityId: id,
          operation: 'delete',
          payload: {'id': id},
        );
      }
    });
  }
}
