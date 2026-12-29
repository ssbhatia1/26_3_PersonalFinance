import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../models/payment_record.dart';
import '../models/recurring_transaction.dart';
import '../../../transactions/data/models/transaction.dart';
import '../../../transactions/data/repositories/transaction_repository.dart';
import '../../../../core/sync/sync_outbox_repository.dart';
import '../../../../core/utils/currency_amount.dart';

class RecurringRepository {
  final AppDatabase _dbManager;
  final TransactionRepository _transactionRepository;
  final SyncOutboxRepository _syncOutbox;
  final _uuid = const Uuid();

  RecurringRepository([
    AppDatabase? dbManager,
    TransactionRepository? txRepo,
    SyncOutboxRepository? syncOutbox,
  ]) : _dbManager = dbManager ?? AppDatabase.instance,
       _transactionRepository = txRepo ?? TransactionRepository(dbManager),
       _syncOutbox = syncOutbox ?? const SyncOutboxRepository();

  Future<List<RecurringTransaction>> getAllRecurring({
    required String userId,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    final query =
        '''
      SELECT 
        rt.*,
        sa.name AS source_account_name,
        da.name AS destination_account_name,
        c.name AS category_name
      FROM ${DatabaseTables.recurringTransactions} rt
      INNER JOIN ${DatabaseTables.accounts} sa ON rt.source_account_id = sa.id AND sa.account_token IS NOT NULL AND sa.account_token != ''
      LEFT JOIN ${DatabaseTables.accounts} da ON rt.destination_account_id = da.id AND ${_ownerCondition('da.user_id', userId)}
      LEFT JOIN ${DatabaseTables.categories} c ON rt.category_id = c.id
      WHERE ${_ownerCondition('sa.user_id', userId)}
      ORDER BY rt.next_execution_date ASC
    ''';

    final rows = await db.rawQuery(query, [userId, userId]);
    return rows.map((r) => RecurringTransaction.fromMap(r)).toList();
  }

  Future<RecurringTransaction?> getRecurringById(
    String id, {
    required String userId,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    return _getRecurringById(db, id, userId);
  }

  Future<void> createRecurring(
    RecurringTransaction item, {
    required String userId,
    bool createInitialPaymentRecord = true,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    final now = DateTime.now();

    await db.transaction((txn) async {
      await _ensureOwnedAccounts(
        txn,
        userId: userId,
        accountIds: [
          item.sourceAccountId,
          if (item.destinationAccountId != null) item.destinationAccountId!,
        ],
      );
      await txn.insert(
        DatabaseTables.recurringTransactions,
        item.toMap(),
        conflictAlgorithm: ConflictAlgorithm.fail,
      );
      final accountRows = await txn.query(
        DatabaseTables.accounts,
        columns: ['currency'],
        where: 'id = ?',
        whereArgs: [item.sourceAccountId],
        limit: 1,
      );
      final currency = accountRows.isEmpty
          ? 'INR'
          : accountRows.single['currency'] as String? ?? 'INR';
      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: userId,
        entityType: 'recurring_transaction',
        entityId: item.id,
        operation: 'create',
        payload: {
          'title': item.title,
          'sourceAccountId': item.sourceAccountId,
          'destinationAccountId': item.destinationAccountId,
          'categoryId': item.categoryId,
          'type': item.type,
          'amountMinor': CurrencyAmount.toMinorUnits(item.amount, currency),
          'currencyCode': currency,
          'frequency': item.frequency,
          'intervalCount': item.intervalCount,
          'intervalUnit': item.intervalUnit,
          'startDate': item.startDate.toIso8601String().substring(0, 10),
          'endDate': item.endDate?.toIso8601String().substring(0, 10),
          'nextExecutionDate': item.nextExecutionDate
              .toIso8601String()
              .substring(0, 10),
          'flexibleAmount': item.isFlexibleAmount,
          'active': item.isActive,
        },
      );

      if (createInitialPaymentRecord) {
        final initialRecord = PaymentRecordModel(
          id: _uuid.v4(),
          scheduleId: item.id,
          title: item.title,
          sourceAccountId: item.sourceAccountId,
          destinationAccountId: item.destinationAccountId,
          type: item.type,
          categoryId: item.categoryId,
          amount: item.amount,
          isFlexible: item.isFlexibleAmount,
          dueDate: item.nextExecutionDate,
          status: 'scheduled',
          createdAt: now,
          updatedAt: now,
        );

        await txn.insert(
          DatabaseTables.paymentRecords,
          initialRecord.toMap(),
          conflictAlgorithm: ConflictAlgorithm.fail,
        );
      }
    });
  }

  Future<void> updateRecurring(
    RecurringTransaction item, {
    required String userId,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      final existing = await _getRecurringById(txn, item.id, userId);
      if (existing == null) {
        throw StateError('Schedule not found for this user.');
      }
      await _ensureOwnedAccounts(
        txn,
        userId: userId,
        accountIds: [
          item.sourceAccountId,
          if (item.destinationAccountId != null) item.destinationAccountId!,
        ],
      );
      final changed = await txn.update(
        DatabaseTables.recurringTransactions,
        item.toMap(),
        where: 'id = ? AND source_account_id = ?',
        whereArgs: [item.id, existing.sourceAccountId],
      );
      if (changed != 1) throw StateError('Schedule was already changed.');
      await _enqueueRecurringMutation(txn, userId, item, 'update');
    });
  }

  Future<void> _enqueueRecurringMutation(
    DatabaseExecutor txn,
    String ownerId,
    RecurringTransaction item,
    String operation,
  ) async {
    final accountRows = await txn.query(
      DatabaseTables.accounts,
      columns: ['currency'],
      where: 'id = ?',
      whereArgs: [item.sourceAccountId],
      limit: 1,
    );
    final currency = accountRows.isEmpty
        ? 'INR'
        : accountRows.single['currency'] as String? ?? 'INR';
    await _syncOutbox.enqueueLinkedMutation(
      transaction: txn,
      localOwnerId: ownerId,
      entityType: 'recurring_transaction',
      entityId: item.id,
      operation: operation,
      payload: {
        'title': item.title,
        'sourceAccountId': item.sourceAccountId,
        'destinationAccountId': item.destinationAccountId,
        'categoryId': item.categoryId,
        'type': item.type,
        'amountMinor': CurrencyAmount.toMinorUnits(item.amount, currency),
        'currencyCode': currency,
        'frequency': item.frequency,
        'intervalCount': item.intervalCount,
        'intervalUnit': item.intervalUnit,
        'startDate': item.startDate.toIso8601String().substring(0, 10),
        'endDate': item.endDate?.toIso8601String().substring(0, 10),
        'nextExecutionDate': item.nextExecutionDate.toIso8601String().substring(
          0,
          10,
        ),
        'flexibleAmount': item.isFlexibleAmount,
        'active': item.isActive,
      },
    );
  }

  Future<void> toggleActive(
    String id,
    bool isActive, {
    required String userId,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      final schedule = await _getRecurringById(txn, id, userId);
      if (schedule == null) {
        throw StateError('Schedule not found for this user.');
      }
      final changed = await txn.update(
        DatabaseTables.recurringTransactions,
        {'is_active': isActive ? 1 : 0},
        where: 'id = ? AND source_account_id = ?',
        whereArgs: [id, schedule.sourceAccountId],
      );
      if (changed != 1) throw StateError('Schedule was already changed.');
      await _enqueueRecurringMutation(
        txn,
        userId,
        schedule.copyWith(isActive: isActive),
        'update',
      );
    });
  }

  Future<void> deleteRecurring(String id, {required String userId}) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      final schedule = await _getRecurringById(txn, id, userId);
      if (schedule == null) {
        throw StateError('Schedule not found for this user.');
      }
      // Remove scheduled/pending payment records that have not completed
      await txn.delete(
        DatabaseTables.paymentRecords,
        where: "schedule_id = ? AND status IN ('scheduled', 'pending')",
        whereArgs: [id],
      );
      await txn.delete(
        DatabaseTables.recurringTransactions,
        where: 'id = ?',
        whereArgs: [id],
      );
      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: userId,
        entityType: 'recurring_transaction',
        entityId: id,
        operation: 'delete',
        payload: {'id': id},
      );
    });
  }

  /// Query payment records with joined accounts and category details
  Future<List<PaymentRecordModel>> getPaymentRecords({
    required String userId,
    String? scheduleId,
    String? status,
    DateTime? startDate,
    DateTime? endDate,
    int? limit,
    Set<String>? ownedAccountIds,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    if (ownedAccountIds != null && ownedAccountIds.isEmpty) return [];
    final whereClauses = <String>[];
    final whereArgs = <dynamic>[];

    whereClauses.add(_ownerCondition('sa.user_id', userId));
    whereArgs.add(userId);
    if (ownedAccountIds != null) {
      final placeholders = List.filled(ownedAccountIds.length, '?').join(', ');
      whereClauses.add('pr.source_account_id IN ($placeholders)');
      whereArgs.addAll(ownedAccountIds);
    }
    if (scheduleId != null) {
      whereClauses.add('pr.schedule_id = ?');
      whereArgs.add(scheduleId);
    }
    if (status != null && status.isNotEmpty && status.toLowerCase() != 'all') {
      whereClauses.add('pr.status = ?');
      whereArgs.add(status.toLowerCase());
    }
    if (startDate != null) {
      whereClauses.add('pr.due_date >= ?');
      whereArgs.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      whereClauses.add('pr.due_date <= ?');
      whereArgs.add(endDate.toIso8601String());
    }

    final whereSql = whereClauses.isNotEmpty
        ? 'WHERE ${whereClauses.join(' AND ')}'
        : '';
    final limitSql = limit != null ? 'LIMIT $limit' : '';

    final query =
        '''
      SELECT 
        pr.*,
        sa.name AS source_account_name,
        da.name AS destination_account_name,
        c.name AS category_name,
        c.icon AS category_icon,
        c.color AS category_color
      FROM ${DatabaseTables.paymentRecords} pr
      INNER JOIN ${DatabaseTables.accounts} sa ON pr.source_account_id = sa.id AND sa.account_token IS NOT NULL AND sa.account_token != ''
      LEFT JOIN ${DatabaseTables.accounts} da ON pr.destination_account_id = da.id AND ${_ownerCondition('da.user_id', userId)}
      LEFT JOIN ${DatabaseTables.categories} c ON pr.category_id = c.id
      $whereSql
      ORDER BY pr.due_date DESC, pr.created_at DESC
      $limitSql
    ''';

    final rows = await db.rawQuery(query, [userId, ...whereArgs]);
    return rows.map((r) => PaymentRecordModel.fromMap(r)).toList();
  }

  /// Get a single payment record by ID with joined accounts and category details
  Future<PaymentRecordModel?> getPaymentRecordById(
    String id, {
    required String userId,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    return _getPaymentRecordById(db, id, userId);
  }

  /// Get pending or upcoming scheduled payments
  Future<List<PaymentRecordModel>> getUpcomingAndPendingPayments({
    required String userId,
    int daysAhead = 30,
    Set<String>? ownedAccountIds,
  }) async {
    _validateUserId(userId);
    if (ownedAccountIds != null && ownedAccountIds.isEmpty) return [];
    final db = await _dbManager.database;
    final now = DateTime.now();
    final futureLimit = now.add(Duration(days: daysAhead));
    final accountFilter = ownedAccountIds == null
        ? ''
        : 'AND pr.source_account_id IN (${List.filled(ownedAccountIds.length, '?').join(', ')})';
    final whereArgs = <Object?>[userId, futureLimit.toIso8601String()];
    if (ownedAccountIds != null) whereArgs.addAll(ownedAccountIds);

    final query =
        '''
      SELECT 
        pr.*,
        sa.name AS source_account_name,
        da.name AS destination_account_name,
        c.name AS category_name,
        c.icon AS category_icon,
        c.color AS category_color
      FROM ${DatabaseTables.paymentRecords} pr
      INNER JOIN ${DatabaseTables.accounts} sa ON pr.source_account_id = sa.id AND sa.account_token IS NOT NULL AND sa.account_token != ''
      LEFT JOIN ${DatabaseTables.accounts} da ON pr.destination_account_id = da.id AND ${_ownerCondition('da.user_id', userId)}
      LEFT JOIN ${DatabaseTables.categories} c ON pr.category_id = c.id
      WHERE ${_ownerCondition('sa.user_id', userId)}
        AND pr.status IN ('scheduled', 'pending')
        AND pr.due_date <= ?
        $accountFilter
      ORDER BY pr.due_date ASC
    ''';

    final rows = await db.rawQuery(query, [userId, ...whereArgs]);
    return rows.map((r) => PaymentRecordModel.fromMap(r)).toList();
  }

  /// Execute/Complete a payment record (creates a real transaction in ledger)
  Future<TransactionModel> executePayment(
    String paymentRecordId, {
    required String userId,
    double? overrideAmount,
    DateTime? executionDate,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    final now = executionDate ?? DateTime.now();

    late TransactionModel newTx;
    await db.transaction((txn) async {
      final payment = await _getPaymentRecordById(txn, paymentRecordId, userId);
      if (payment == null) {
        throw StateError('Payment record not found for this user.');
      }
      if (!payment.isScheduled && !payment.isPending) {
        throw StateError('Only scheduled or pending payments can be executed.');
      }
      await _ensureOwnedAccounts(
        txn,
        userId: userId,
        accountIds: [
          payment.sourceAccountId,
          if (payment.destinationAccountId != null)
            payment.destinationAccountId!,
        ],
      );
      final finalAmount = overrideAmount != null && overrideAmount > 0
          ? overrideAmount
          : payment.amount;
      if (!finalAmount.isFinite || finalAmount <= 0) {
        throw ArgumentError('Payment amount must be greater than zero.');
      }

      final newTxId = _uuid.v4();
      newTx = TransactionModel(
        id: newTxId,
        sourceAccountId: payment.sourceAccountId,
        destinationAccountId: payment.destinationAccountId,
        type: payment.type,
        categoryId: payment.categoryId,
        amount: finalAmount,
        date: now,
        description: '${payment.title} (Scheduled Payment)',
        payeePayer: 'Scheduled',
        status: 'completed',
        isRecurringInstanceOf: payment.scheduleId,
        createdAt: now,
        updatedAt: now,
      );
      await _transactionRepository.createTransactionInTransaction(txn, newTx);

      final updated = await txn.update(
        DatabaseTables.paymentRecords,
        {
          'status': 'completed',
          'amount': finalAmount,
          'transaction_id': newTxId,
          'execution_date': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
        where: "id = ? AND status IN ('scheduled', 'pending')",
        whereArgs: [paymentRecordId],
      );
      if (updated != 1) {
        throw StateError('Payment was already changed.');
      }

      if (payment.scheduleId != null) {
        final schedule = await _getRecurringById(
          txn,
          payment.scheduleId!,
          userId,
        );
        if (schedule == null) {
          throw StateError('Recurring schedule not found for this user.');
        }
        if (schedule.isOneTime) {
          await txn.update(
            DatabaseTables.recurringTransactions,
            schedule.copyWith(isActive: false, lastExecutedAt: now).toMap(),
            where: 'id = ?',
            whereArgs: [schedule.id],
          );
        } else {
          final nextDate = schedule.calculateNextDate(
            schedule.nextExecutionDate,
          );
          final shouldStayActive =
              schedule.endDate == null || nextDate.isBefore(schedule.endDate!);

          await txn.update(
            DatabaseTables.recurringTransactions,
            schedule
                .copyWith(
                  lastExecutedAt: now,
                  nextExecutionDate: nextDate,
                  isActive: shouldStayActive,
                )
                .toMap(),
            where: 'id = ?',
            whereArgs: [schedule.id],
          );

          if (shouldStayActive) {
            // Queue up the next scheduled payment record
            final nextRecord = PaymentRecordModel(
              id: _uuid.v4(),
              scheduleId: schedule.id,
              title: schedule.title,
              sourceAccountId: schedule.sourceAccountId,
              destinationAccountId: schedule.destinationAccountId,
              type: schedule.type,
              categoryId: schedule.categoryId,
              amount: schedule.amount,
              isFlexible: schedule.isFlexibleAmount,
              dueDate: nextDate,
              status: 'scheduled',
              createdAt: now,
              updatedAt: now,
            );

            await txn.insert(
              DatabaseTables.paymentRecords,
              nextRecord.toMap(),
              conflictAlgorithm: ConflictAlgorithm.fail,
            );
          }
        }
      }
    });

    return newTx;
  }

  /// Undo/Reverse an executed payment record
  Future<void> undoPayment(
    String paymentRecordId, {
    required String userId,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      final payment = await _getPaymentRecordById(txn, paymentRecordId, userId);
      if (payment == null) {
        throw StateError('Payment record not found for this user.');
      }
      if (!payment.isCompleted) {
        throw StateError('Only completed payments can be undone.');
      }

      await _ensureOwnedAccounts(
        txn,
        userId: userId,
        accountIds: [
          payment.sourceAccountId,
          if (payment.destinationAccountId != null)
            payment.destinationAccountId!,
        ],
      );
      if (payment.transactionId != null) {
        final transactionRows = await txn.rawQuery(
          '''
          SELECT t.id
          FROM ${DatabaseTables.transactions} t
          INNER JOIN ${DatabaseTables.accounts} a ON a.id = t.source_account_id
          WHERE t.id = ? AND ${_ownerCondition('a.user_id', userId)}
          LIMIT 1
          ''',
          [payment.transactionId, userId],
        );
        if (transactionRows.isEmpty) {
          throw StateError('Linked transaction not found for this user.');
        }
        await _transactionRepository.deleteTransactionInTransaction(
          txn,
          payment.transactionId!,
        );
      }

      final revertedStatus = payment.isFlexible ? 'pending' : 'scheduled';
      final reverted = await txn.update(
        DatabaseTables.paymentRecords,
        {
          'status': revertedStatus,
          'transaction_id': null,
          'execution_date': null,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: "id = ? AND status = 'completed'",
        whereArgs: [paymentRecordId],
      );
      if (reverted != 1) throw StateError('Payment was already changed.');

      if (payment.scheduleId != null) {
        final schedule = await _getRecurringById(
          txn,
          payment.scheduleId!,
          userId,
        );
        if (schedule != null) {
          if (schedule.isOneTime) {
            await txn.update(
              DatabaseTables.recurringTransactions,
              {
                'is_active': 1,
                'last_executed_at': null,
                'next_execution_date': payment.dueDate.toIso8601String(),
              },
              where: 'id = ?',
              whereArgs: [schedule.id],
            );
          } else {
            // Delete forward-queued record generated for the next cycle
            await txn.delete(
              DatabaseTables.paymentRecords,
              where:
                  "schedule_id = ? AND status IN ('scheduled', 'pending') AND due_date > ?",
              whereArgs: [schedule.id, payment.dueDate.toIso8601String()],
            );

            // Revert schedule next execution date back to this payment's due date
            await txn.update(
              DatabaseTables.recurringTransactions,
              {
                'next_execution_date': payment.dueDate.toIso8601String(),
                'last_executed_at': null,
                'is_active': 1,
              },
              where: 'id = ?',
              whereArgs: [schedule.id],
            );
          }
        }
      }
    });
  }

  /// Update an existing payment record (e.g. from history or upcoming)
  Future<void> updatePaymentRecord(
    PaymentRecordModel updatedRecord, {
    required String userId,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    final now = DateTime.now();

    await db.transaction((txn) async {
      final existing = await _getPaymentRecordById(
        txn,
        updatedRecord.id,
        userId,
      );
      if (existing == null) {
        throw StateError('Payment record not found for this user.');
      }
      if (updatedRecord.transactionId != null &&
          updatedRecord.transactionId != existing.transactionId) {
        throw StateError('Payment record transaction cannot be replaced.');
      }
      if (!const {
        'scheduled',
        'pending',
        'completed',
        'skipped',
        'failed',
      }.contains(updatedRecord.status.toLowerCase())) {
        throw ArgumentError('Unsupported payment status.');
      }
      if (!updatedRecord.amount.isFinite ||
          (updatedRecord.isCompleted && updatedRecord.amount <= 0)) {
        throw ArgumentError('Completed payment amount must be positive.');
      }
      await _ensureOwnedAccounts(
        txn,
        userId: userId,
        accountIds: [
          updatedRecord.sourceAccountId,
          if (updatedRecord.destinationAccountId != null)
            updatedRecord.destinationAccountId!,
        ],
      );

      String? currentTxId = existing.transactionId;
      if (updatedRecord.isCompleted) {
        if (currentTxId != null) {
          final transactionRows = await txn.rawQuery(
            '''
            SELECT t.*
            FROM ${DatabaseTables.transactions} t
            INNER JOIN ${DatabaseTables.accounts} a ON a.id = t.source_account_id
            WHERE t.id = ? AND ${_ownerCondition('a.user_id', userId)}
            LIMIT 1
            ''',
            [currentTxId, userId],
          );
          if (transactionRows.isEmpty) {
            throw StateError('Linked transaction not found for this user.');
          }
          final existingTx = TransactionModel.fromMap(transactionRows.single);
          final updatedTx = existingTx.copyWith(
            amount: updatedRecord.amount,
            sourceAccountId: updatedRecord.sourceAccountId,
            destinationAccountId: updatedRecord.destinationAccountId,
            type: updatedRecord.type,
            categoryId: updatedRecord.categoryId,
            description: '${updatedRecord.title} (Scheduled Payment)',
            date: updatedRecord.executionDate ?? updatedRecord.dueDate,
            status: 'completed',
            updatedAt: now,
          );
          await _transactionRepository.updateTransactionInTransaction(
            txn,
            updatedTx,
          );
        } else {
          currentTxId = _uuid.v4();
          final newTx = TransactionModel(
            id: currentTxId,
            sourceAccountId: updatedRecord.sourceAccountId,
            destinationAccountId: updatedRecord.destinationAccountId,
            type: updatedRecord.type,
            categoryId: updatedRecord.categoryId,
            amount: updatedRecord.amount,
            date: updatedRecord.executionDate ?? now,
            description: '${updatedRecord.title} (Scheduled Payment)',
            payeePayer: 'Scheduled',
            status: 'completed',
            isRecurringInstanceOf: updatedRecord.scheduleId,
            createdAt: now,
            updatedAt: now,
          );
          await _transactionRepository.createTransactionInTransaction(
            txn,
            newTx,
          );
        }
      } else if (currentTxId != null) {
        final transactionRows = await txn.rawQuery(
          '''
          SELECT t.id
          FROM ${DatabaseTables.transactions} t
          INNER JOIN ${DatabaseTables.accounts} a ON a.id = t.source_account_id
          WHERE t.id = ? AND ${_ownerCondition('a.user_id', userId)}
          LIMIT 1
          ''',
          [currentTxId, userId],
        );
        if (transactionRows.isEmpty) {
          throw StateError('Linked transaction not found for this user.');
        }
        await _transactionRepository.deleteTransactionInTransaction(
          txn,
          currentTxId,
        );
        currentTxId = null;
      }

      await txn.update(
        DatabaseTables.paymentRecords,
        {
          'title': updatedRecord.title,
          'amount': updatedRecord.amount,
          'source_account_id': updatedRecord.sourceAccountId,
          'destination_account_id': updatedRecord.destinationAccountId,
          'type': updatedRecord.type,
          'category_id': updatedRecord.categoryId,
          'is_flexible': updatedRecord.isFlexible ? 1 : 0,
          'due_date': updatedRecord.dueDate.toIso8601String(),
          'status': updatedRecord.status,
          'transaction_id': currentTxId,
          'execution_date': updatedRecord.isCompleted
              ? (updatedRecord.executionDate ?? now).toIso8601String()
              : null,
          'notes': updatedRecord.notes,
          'failure_reason': updatedRecord.failureReason,
          'updated_at': now.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [updatedRecord.id],
      );
    });
  }

  /// Skip this cycle of a scheduled payment
  Future<void> skipPayment(
    String paymentRecordId, {
    required String userId,
    String? reason,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    final now = DateTime.now();

    await db.transaction((txn) async {
      final payment = await _getPaymentRecordById(txn, paymentRecordId, userId);
      if (payment == null) {
        throw StateError('Payment record not found for this user.');
      }
      if (!payment.isScheduled && !payment.isPending) {
        throw StateError('Only scheduled or pending payments can be skipped.');
      }
      final changed = await txn.update(
        DatabaseTables.paymentRecords,
        {
          'status': 'skipped',
          'notes': reason ?? 'Skipped by user',
          'execution_date': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
        where: "id = ? AND status IN ('scheduled', 'pending')",
        whereArgs: [paymentRecordId],
      );
      if (changed != 1) throw StateError('Payment was already changed.');

      if (payment.scheduleId != null) {
        final schedule = await _getRecurringById(
          txn,
          payment.scheduleId!,
          userId,
        );
        if (schedule == null) return;
        if (schedule.isOneTime) {
          await txn.update(
            DatabaseTables.recurringTransactions,
            schedule.copyWith(isActive: false, lastExecutedAt: now).toMap(),
            where: 'id = ?',
            whereArgs: [schedule.id],
          );
        } else {
          final nextDate = schedule.calculateNextDate(
            schedule.nextExecutionDate,
          );
          final shouldStayActive =
              schedule.endDate == null || nextDate.isBefore(schedule.endDate!);

          await txn.update(
            DatabaseTables.recurringTransactions,
            schedule
                .copyWith(
                  lastExecutedAt: now,
                  nextExecutionDate: nextDate,
                  isActive: shouldStayActive,
                )
                .toMap(),
            where: 'id = ?',
            whereArgs: [schedule.id],
          );

          if (shouldStayActive) {
            final nextRecord = PaymentRecordModel(
              id: _uuid.v4(),
              scheduleId: schedule.id,
              title: schedule.title,
              sourceAccountId: schedule.sourceAccountId,
              destinationAccountId: schedule.destinationAccountId,
              type: schedule.type,
              categoryId: schedule.categoryId,
              amount: schedule.amount,
              isFlexible: schedule.isFlexibleAmount,
              dueDate: nextDate,
              status: 'scheduled',
              createdAt: now,
              updatedAt: now,
            );
            await txn.insert(
              DatabaseTables.paymentRecords,
              nextRecord.toMap(),
              conflictAlgorithm: ConflictAlgorithm.fail,
            );
          }
        }
      }
    });
  }

  /// Mark a payment record as failed (e.g. insufficient funds or manual mark)
  Future<void> failPayment(
    String paymentRecordId, {
    required String userId,
    required String failureReason,
  }) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    final now = DateTime.now();

    await db.transaction((txn) async {
      final payment = await _getPaymentRecordById(txn, paymentRecordId, userId);
      if (payment == null) {
        throw StateError('Payment record not found for this user.');
      }
      if (!payment.isScheduled && !payment.isPending) {
        throw StateError('Only scheduled or pending payments can fail.');
      }
      final changed = await txn.update(
        DatabaseTables.paymentRecords,
        {
          'status': 'failed',
          'failure_reason': failureReason,
          'execution_date': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
        where: "id = ? AND status IN ('scheduled', 'pending')",
        whereArgs: [paymentRecordId],
      );
      if (changed != 1) throw StateError('Payment was already changed.');
    });
  }

  /// Process due recurring transactions and scheduled payments
  Future<int> processDueRecurringTransactions({required String userId}) async {
    _validateUserId(userId);
    final db = await _dbManager.database;
    final now = DateTime.now();

    final ownerClause = userId == 'usr_demo_primary'
        ? '(user_id = ? OR user_id IS NULL)'
        : 'user_id = ?';
    final ownedAccountRows = await db.query(
      DatabaseTables.accounts,
      columns: ['id'],
      where:
          "account_token IS NOT NULL AND account_token != '' AND $ownerClause",
      whereArgs: [userId],
    );
    final ownedAccountIds = ownedAccountRows
        .map((row) => row['id'] as String)
        .toSet();
    if (ownedAccountIds.isEmpty) return 0;
    final accountPlaceholders = List.filled(
      ownedAccountIds.length,
      '?',
    ).join(', ');

    // 1. Find all scheduled payment records that are due (due_date <= now)
    final duePaymentRows = await db.query(
      DatabaseTables.paymentRecords,
      where:
          'source_account_id IN ($accountPlaceholders) AND status = ? AND due_date <= ?',
      whereArgs: [...ownedAccountIds, 'scheduled', now.toIso8601String()],
    );

    int processedCount = 0;

    for (final row in duePaymentRows) {
      final payment = PaymentRecordModel.fromMap(row);
      if (payment.isFlexible) {
        // Flexible payments become 'pending' so user can review and input exact amount
        final changed = await db.update(
          DatabaseTables.paymentRecords,
          {'status': 'pending', 'updated_at': now.toIso8601String()},
          where: "id = ? AND status = 'scheduled'",
          whereArgs: [payment.id],
        );
        if (changed == 1) processedCount++;
      } else {
        // Fixed payments can execute automatically
        try {
          await executePayment(payment.id, userId: userId);
          processedCount++;
        } catch (e) {
          final current = await getPaymentRecordById(
            payment.id,
            userId: userId,
          );
          if (current != null && (current.isScheduled || current.isPending)) {
            await failPayment(
              payment.id,
              userId: userId,
              failureReason: 'Auto-processing error: $e',
            );
          }
        }
      }
    }

    // 2. Catch up any active recurring schedule that doesn't have an active payment record
    final activeSchedules = (await getAllRecurring(
      userId: userId,
    )).where((schedule) => schedule.isActive).toList();

    for (final schedule in activeSchedules) {
      final record = await db.transaction((txn) async {
        final existingRecords = await txn.query(
          DatabaseTables.paymentRecords,
          where: "schedule_id = ? AND status IN ('scheduled', 'pending')",
          whereArgs: [schedule.id],
          limit: 1,
        );
        if (existingRecords.isNotEmpty) return null;
        // Create scheduled record for next execution date
        final isDue = schedule.nextExecutionDate.isBefore(now);
        final status = isDue
            ? (schedule.isFlexibleAmount ? 'pending' : 'scheduled')
            : 'scheduled';

        final newRecord = PaymentRecordModel(
          id: _uuid.v4(),
          scheduleId: schedule.id,
          title: schedule.title,
          sourceAccountId: schedule.sourceAccountId,
          destinationAccountId: schedule.destinationAccountId,
          type: schedule.type,
          categoryId: schedule.categoryId,
          amount: schedule.amount,
          isFlexible: schedule.isFlexibleAmount,
          dueDate: schedule.nextExecutionDate,
          status: status,
          createdAt: now,
          updatedAt: now,
        );

        await txn.insert(
          DatabaseTables.paymentRecords,
          newRecord.toMap(),
          conflictAlgorithm: ConflictAlgorithm.fail,
        );
        return isDue && !schedule.isFlexibleAmount ? newRecord : null;
      });
      if (record != null) {
        try {
          await executePayment(record.id, userId: userId);
          processedCount++;
        } catch (e) {
          final current = await getPaymentRecordById(record.id, userId: userId);
          if (current != null && (current.isScheduled || current.isPending)) {
            await failPayment(
              record.id,
              userId: userId,
              failureReason: 'Auto-processing error: $e',
            );
          }
        }
      }
    }

    return processedCount;
  }

  /// Aggregated analytics for Reports section
  Future<Map<String, dynamic>> getPaymentAnalytics({
    DateTime? startDate,
    DateTime? endDate,
    required String userId,
    Set<String>? ownedAccountIds,
  }) async {
    _validateUserId(userId);
    final now = DateTime.now();

    final effectiveStart = startDate ?? DateTime(now.year, now.month, 1);
    final effectiveEnd =
        endDate ?? DateTime(now.year, now.month + 1, 0, 23, 59, 59);

    final allRecords = await getPaymentRecords(
      userId: userId,
      startDate: effectiveStart,
      endDate: effectiveEnd,
      ownedAccountIds: ownedAccountIds,
    );
    final activeSchedules = (await getAllRecurring(
      userId: userId,
    )).where((schedule) => schedule.isActive).toList();
    final accountIds = <String>{
      ...allRecords.map((record) => record.sourceAccountId),
      ...activeSchedules.map((schedule) => schedule.sourceAccountId),
    };
    final currencyByAccountId = <String, String>{};
    if (accountIds.isNotEmpty) {
      final placeholders = List.filled(accountIds.length, '?').join(', ');
      final db = await _dbManager.database;
      final accounts = await db.query(
        DatabaseTables.accounts,
        columns: ['id', 'currency'],
        where:
            'id IN ($placeholders) AND ${_ownerCondition('user_id', userId)}',
        whereArgs: [...accountIds, userId],
      );
      for (final account in accounts) {
        final currency = account['currency'] as String?;
        currencyByAccountId[account['id'] as String] =
            currency == null || currency.trim().isEmpty ? 'UNKNOWN' : currency;
      }
    }

    double completedTotal = 0.0;
    int completedCount = 0;
    double pendingTotal = 0.0;
    int pendingCount = 0;
    double scheduledTotal = 0.0;
    int scheduledCount = 0;
    double skippedTotal = 0.0;
    int skippedCount = 0;
    double failedTotal = 0.0;
    int failedCount = 0;
    final totalsByCurrency = <String, Map<String, dynamic>>{};

    Map<String, dynamic> currencyTotals(String currency) =>
        totalsByCurrency.putIfAbsent(
          currency,
          () => {
            'completedTotal': 0.0,
            'completedCount': 0,
            'pendingTotal': 0.0,
            'pendingCount': 0,
            'scheduledTotal': 0.0,
            'scheduledCount': 0,
            'skippedTotal': 0.0,
            'skippedCount': 0,
            'failedTotal': 0.0,
            'failedCount': 0,
            'totalCommittedAmount': 0.0,
            'totalMonthlyRecurringCommitment': 0.0,
            'categoryCommitments': <String, double>{},
          },
        );

    for (final p in allRecords) {
      final currency = currencyByAccountId[p.sourceAccountId] ?? 'UNKNOWN';
      final totals = currencyTotals(currency);
      switch (p.status.toLowerCase()) {
        case 'completed':
          completedTotal += p.amount;
          completedCount++;
          totals['completedTotal'] += p.amount;
          totals['completedCount']++;
          break;
        case 'pending':
          pendingTotal += p.amount;
          pendingCount++;
          totals['pendingTotal'] += p.amount;
          totals['pendingCount']++;
          break;
        case 'scheduled':
          scheduledTotal += p.amount;
          scheduledCount++;
          totals['scheduledTotal'] += p.amount;
          totals['scheduledCount']++;
          break;
        case 'skipped':
          skippedTotal += p.amount;
          skippedCount++;
          totals['skippedTotal'] += p.amount;
          totals['skippedCount']++;
          break;
        case 'failed':
          failedTotal += p.amount;
          failedCount++;
          totals['failedTotal'] += p.amount;
          totals['failedCount']++;
          break;
      }
      if (p.isCompleted || p.isPending || p.isScheduled) {
        totals['totalCommittedAmount'] += p.amount;
      }
    }

    // Active recurring commitments breakdown by category
    double totalMonthlyRecurringCommitment = 0.0;
    final Map<String, double> categoryRecurringCommitment = {};

    for (final s in activeSchedules.where((s) => s.isActive)) {
      double monthlyEquivalent = s.amount;
      switch (s.frequency.toLowerCase()) {
        case 'daily':
          monthlyEquivalent = s.amount * 30;
          break;
        case 'weekly':
          monthlyEquivalent = s.amount * 4.33;
          break;
        case 'quarterly':
          monthlyEquivalent = s.amount / 3;
          break;
        case 'yearly':
          monthlyEquivalent = s.amount / 12;
          break;
        case 'once':
          monthlyEquivalent = 0.0;
          break;
        case 'custom':
          if (s.intervalUnit == 'days') {
            monthlyEquivalent =
                s.amount * (30 / (s.intervalCount > 0 ? s.intervalCount : 1));
          } else if (s.intervalUnit == 'weeks') {
            monthlyEquivalent =
                s.amount * (4.33 / (s.intervalCount > 0 ? s.intervalCount : 1));
          } else if (s.intervalUnit == 'years') {
            monthlyEquivalent =
                s.amount / (12 * (s.intervalCount > 0 ? s.intervalCount : 1));
          } else {
            monthlyEquivalent =
                s.amount / (s.intervalCount > 0 ? s.intervalCount : 1);
          }
          break;
        case 'monthly':
        default:
          monthlyEquivalent = s.amount;
          break;
      }

      totalMonthlyRecurringCommitment += monthlyEquivalent;
      final cat = s.categoryName ?? 'Other';
      categoryRecurringCommitment[cat] =
          (categoryRecurringCommitment[cat] ?? 0.0) + monthlyEquivalent;
      final totals = currencyTotals(
        currencyByAccountId[s.sourceAccountId] ?? 'UNKNOWN',
      );
      totals['totalMonthlyRecurringCommitment'] += monthlyEquivalent;
      final categoryTotals =
          totals['categoryCommitments'] as Map<String, double>;
      categoryTotals[cat] = (categoryTotals[cat] ?? 0.0) + monthlyEquivalent;
    }

    final categoryCommitmentsList =
        categoryRecurringCommitment.entries.map((e) {
          final pct = totalMonthlyRecurringCommitment > 0
              ? (e.value / totalMonthlyRecurringCommitment * 100)
              : 0.0;
          return {'categoryName': e.key, 'amount': e.value, 'percentage': pct};
        }).toList()..sort(
          (a, b) => (b['amount'] as double).compareTo(a['amount'] as double),
        );

    final upcomingForecast = await getUpcomingAndPendingPayments(
      userId: userId,
      daysAhead: 30,
      ownedAccountIds: ownedAccountIds,
    );

    for (final totals in totalsByCurrency.values) {
      final categoryTotals =
          totals['categoryCommitments'] as Map<String, double>;
      totals['categoryCommitments'] =
          categoryTotals.entries
              .map(
                (entry) => {'categoryName': entry.key, 'amount': entry.value},
              )
              .toList()
            ..sort(
              (a, b) =>
                  (b['amount'] as double).compareTo(a['amount'] as double),
            );
    }

    return {
      'completedTotal': completedTotal,
      'completedCount': completedCount,
      'pendingTotal': pendingTotal,
      'pendingCount': pendingCount,
      'scheduledTotal': scheduledTotal,
      'scheduledCount': scheduledCount,
      'skippedTotal': skippedTotal,
      'skippedCount': skippedCount,
      'failedTotal': failedTotal,
      'failedCount': failedCount,
      'totalCommittedAmount': completedTotal + pendingTotal + scheduledTotal,
      'totalMonthlyRecurringCommitment': totalMonthlyRecurringCommitment,
      'categoryCommitments': categoryCommitmentsList,
      'upcomingForecast': upcomingForecast,
      'recentRecords': allRecords.take(15).toList(),
      'statusBreakdown': {
        'completed': completedCount,
        'pending': pendingCount,
        'scheduled': scheduledCount,
        'skipped': skippedCount,
        'failed': failedCount,
      },
      'totalsByCurrency': totalsByCurrency,
    };
  }

  String _ownerCondition(String column, String userId) =>
      userId == 'usr_demo_primary'
      ? '($column = ? OR $column IS NULL)'
      : '$column = ?';

  void _validateUserId(String userId) {
    if (userId.trim().isEmpty) {
      throw ArgumentError(
        'A signed-in user is required for payment operations.',
      );
    }
  }

  Future<void> _ensureOwnedAccounts(
    DatabaseExecutor executor, {
    required String userId,
    required Iterable<String> accountIds,
  }) async {
    for (final accountId in accountIds.toSet()) {
      final rows = await executor.query(
        DatabaseTables.accounts,
        columns: ['id'],
        where: 'id = ? AND ${_ownerCondition('user_id', userId)}',
        whereArgs: [accountId, userId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Account not found for this user.');
      }
    }
  }

  Future<RecurringTransaction?> _getRecurringById(
    DatabaseExecutor executor,
    String id,
    String userId,
  ) async {
    final rows = await executor.rawQuery(
      '''
      SELECT
        rt.*,
        sa.name AS source_account_name,
        da.name AS destination_account_name,
        c.name AS category_name
      FROM ${DatabaseTables.recurringTransactions} rt
      INNER JOIN ${DatabaseTables.accounts} sa ON rt.source_account_id = sa.id
      LEFT JOIN ${DatabaseTables.accounts} da ON rt.destination_account_id = da.id AND ${_ownerCondition('da.user_id', userId)}
      LEFT JOIN ${DatabaseTables.categories} c ON rt.category_id = c.id
      WHERE rt.id = ? AND ${_ownerCondition('sa.user_id', userId)}
      LIMIT 1
      ''',
      [userId, id, userId],
    );
    if (rows.isEmpty) return null;
    return RecurringTransaction.fromMap(rows.single);
  }

  Future<PaymentRecordModel?> _getPaymentRecordById(
    DatabaseExecutor executor,
    String id,
    String userId,
  ) async {
    final rows = await executor.rawQuery(
      '''
      SELECT
        pr.*,
        sa.name AS source_account_name,
        da.name AS destination_account_name,
        c.name AS category_name,
        c.icon AS category_icon,
        c.color AS category_color
      FROM ${DatabaseTables.paymentRecords} pr
      INNER JOIN ${DatabaseTables.accounts} sa ON pr.source_account_id = sa.id
      LEFT JOIN ${DatabaseTables.accounts} da ON pr.destination_account_id = da.id AND ${_ownerCondition('da.user_id', userId)}
      LEFT JOIN ${DatabaseTables.categories} c ON pr.category_id = c.id
      WHERE pr.id = ? AND sa.account_token IS NOT NULL AND sa.account_token != '' AND ${_ownerCondition('sa.user_id', userId)}
      LIMIT 1
      ''',
      [userId, id, userId],
    );
    if (rows.isEmpty) return null;
    return PaymentRecordModel.fromMap(rows.single);
  }
}
