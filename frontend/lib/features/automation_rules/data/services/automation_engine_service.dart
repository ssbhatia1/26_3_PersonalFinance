import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../models/automation_rule.dart';
import '../repositories/automation_rule_repository.dart';

/// Deterministic, explicit, in-app rule evaluator.
/// Does NOT claim OS background daemon execution when the app is terminated.
class AutomationEngineService {
  final AppDatabase _dbManager;
  final AutomationRuleRepository _repository;

  AutomationEngineService(this._dbManager, this._repository);

  Future<AutomationRunResult> runAllRules({
    required String ownerId,
    DateTime? now,
  }) async {
    final referenceNow = now ?? DateTime.now();
    final rules = await _repository.listRules(ownerId, enabledOnly: true);
    int succeeded = 0;
    int skipped = 0;
    int failed = 0;

    for (final rule in rules) {
      try {
        final counts = switch (rule.triggerType) {
          AutomationTriggerTypes.transactionCreated =>
            await _evaluateTransactionRule(ownerId, rule),
          AutomationTriggerTypes.budgetThreshold =>
            await _evaluateBudgetRule(ownerId, rule),
          AutomationTriggerTypes.billDue =>
            await _evaluateBillDueRule(ownerId, rule, referenceNow),
          _ => (succeeded: 0, skipped: 1, failed: 0),
        };
        succeeded += counts.succeeded;
        skipped += counts.skipped;
        failed += counts.failed;
      } catch (e) {
        failed++;
        await _repository.recordExecution(
          ownerId: ownerId,
          ruleId: rule.id,
          targetEntityType: 'rule',
          targetEntityId: rule.id,
          dedupKey: 'rule_error:${referenceNow.toIso8601String().substring(0, 10)}',
          status: 'failed',
          summary: 'Rule evaluation failed safely',
          errorMessage: e.toString(),
        );
      }
    }

    return AutomationRunResult(
      evaluatedRules: rules.length,
      succeededCount: succeeded,
      skippedCount: skipped,
      failedCount: failed,
    );
  }

  Future<({int succeeded, int skipped, int failed})> _evaluateTransactionRule(
    String ownerId,
    AutomationRule rule,
  ) async {
    final db = await _dbManager.database;
    final rows = await db.rawQuery(
      '''
      SELECT t.id, t.type, t.amount, t.description, t.notes, t.category_id
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} a
        ON a.id = t.source_account_id AND a.user_id = ? AND a.is_deleted = 0
      WHERE t.is_deleted = 0
      ORDER BY t.date DESC
      LIMIT 200
      ''',
      [ownerId],
    );

    final containsRaw =
        (rule.condition['descriptionContains'] as String?)?.trim().toLowerCase() ?? '';
    final requiredType =
        (rule.condition['transactionType'] as String?)?.trim().toLowerCase();
    final minAmount = (rule.condition['minAmount'] as num?)?.toDouble();

    int succeeded = 0;
    int skipped = 0;
    int failed = 0;

    for (final tx in rows) {
      final txId = tx['id'] as String;
      final txType = ((tx['type'] as String?) ?? '').toLowerCase();
      final amount = (tx['amount'] as num).toDouble();
      final description = ((tx['description'] as String?) ?? '').toLowerCase();

      if (requiredType != null &&
          requiredType.isNotEmpty &&
          txType != requiredType) {
        continue;
      }
      if (containsRaw.isNotEmpty && !description.contains(containsRaw)) {
        continue;
      }
      if (minAmount != null && amount < minAmount) {
        continue;
      }

      final dedupKey = 'tx:$txId';
      if (await _repository.hasExecution(
        ownerId: ownerId,
        ruleId: rule.id,
        dedupKey: dedupKey,
      )) {
        skipped++;
        continue;
      }

      try {
        final summary = await _applyTransactionAction(
          ownerId: ownerId,
          rule: rule,
          tx: tx,
          dedupKey: dedupKey,
        );
        await _repository.recordExecution(
          ownerId: ownerId,
          ruleId: rule.id,
          targetEntityType: 'transaction',
          targetEntityId: txId,
          dedupKey: dedupKey,
          status: 'succeeded',
          summary: summary,
        );
        succeeded++;
      } catch (e) {
        failed++;
        await _repository.recordExecution(
          ownerId: ownerId,
          ruleId: rule.id,
          targetEntityType: 'transaction',
          targetEntityId: txId,
          dedupKey: dedupKey,
          status: 'failed',
          summary: 'Action failed for transaction $txId',
          errorMessage: e.toString(),
        );
      }
    }
    return (succeeded: succeeded, skipped: skipped, failed: failed);
  }

  Future<String> _applyTransactionAction({
    required String ownerId,
    required AutomationRule rule,
    required Map<String, dynamic> tx,
    required String dedupKey,
  }) async {
    final db = await _dbManager.database;
    final txId = tx['id'] as String;
    switch (rule.actionType) {
      case AutomationActionTypes.assignCategory:
        final categoryId = (rule.action['categoryId'] as String).trim();
        final catRows = await db.query(
          DatabaseTables.categories,
          columns: ['id', 'name'],
          where: 'id = ?',
          whereArgs: [categoryId],
          limit: 1,
        );
        if (catRows.isEmpty) {
          throw StateError('Target category $categoryId does not exist.');
        }
        await db.update(
          DatabaseTables.transactions,
          {'category_id': categoryId},
          where: 'id = ?',
          whereArgs: [txId],
        );
        return 'Assigned category "${catRows.first['name']}" to transaction';
      case AutomationActionTypes.appendNote:
        final noteToAppend = (rule.action['note'] as String).trim();
        final existing = ((tx['notes'] as String?) ?? '').trim();
        final merged = existing.isEmpty ? noteToAppend : '$existing\n$noteToAppend';
        await db.update(
          DatabaseTables.transactions,
          {'notes': merged},
          where: 'id = ?',
          whereArgs: [txId],
        );
        return 'Appended note "$noteToAppend" to transaction';
      case AutomationActionTypes.createNotification:
        final title = (rule.action['title'] as String).trim();
        final body = ((rule.action['body'] as String?)?.trim().isNotEmpty == true)
            ? (rule.action['body'] as String).trim()
            : 'Rule "${rule.name}" matched transaction ${tx['description'] ?? txId}.';
        await _repository.createLocalNotification(
          ownerId: ownerId,
          sourceEventId: '${rule.id}:$dedupKey',
          title: title,
          body: body,
        );
        return 'Created notification "$title"';
      default:
        throw StateError('Unsupported action: ${rule.actionType}');
    }
  }

  Future<({int succeeded, int skipped, int failed})> _evaluateBudgetRule(
    String ownerId,
    AutomationRule rule,
  ) async {
    final db = await _dbManager.database;
    final thresholdPercent =
        (rule.condition['thresholdPercent'] as num).toDouble();
    final filterCategoryId =
        (rule.condition['categoryId'] as String?)?.trim();

    final budgetRows = await db.query(
      DatabaseTables.budgets,
      where: filterCategoryId != null && filterCategoryId.isNotEmpty
          ? 'category_id = ?'
          : null,
      whereArgs: filterCategoryId != null && filterCategoryId.isNotEmpty
          ? [filterCategoryId]
          : null,
    );

    int succeeded = 0;
    int skipped = 0;

    for (final budget in budgetRows) {
      final budgetOwner = budget['owner_id'] as String?;
      if (budgetOwner != null && budgetOwner.isNotEmpty && budgetOwner != ownerId) {
        continue;
      }
      final limit = (budget['amount_limit'] as num?)?.toDouble() ?? 0;
      if (limit <= 0) continue;

      final budgetId = budget['id'] as String;
      final categoryId = budget['category_id'] as String?;
      final startDate = budget['start_date'] as String;
      final endDate = budget['end_date'] as String;

      final spendRows = await db.rawQuery(
        '''
        SELECT COALESCE(SUM(t.amount), 0) AS total_spent
        FROM ${DatabaseTables.transactions} t
        INNER JOIN ${DatabaseTables.accounts} a
          ON a.id = t.source_account_id AND a.user_id = ? AND a.is_deleted = 0
        WHERE t.is_deleted = 0 AND t.type = 'expense'
          AND t.date >= ? AND t.date <= ?
          ${categoryId != null && categoryId.isNotEmpty ? 'AND t.category_id = ?' : ''}
        ''',
        [
          ownerId,
          startDate,
          endDate,
          if (categoryId != null && categoryId.isNotEmpty) categoryId,
        ],
      );
      final spent = (spendRows.first['total_spent'] as num?)?.toDouble() ?? 0;
      final ratioPercent = (spent / limit) * 100.0;
      if (ratioPercent < thresholdPercent) continue;

      final dedupKey = 'budget:$budgetId:$startDate:$endDate:${thresholdPercent.round()}';
      if (await _repository.hasExecution(
        ownerId: ownerId,
        ruleId: rule.id,
        dedupKey: dedupKey,
      )) {
        skipped++;
        continue;
      }

      final title = ((rule.action['title'] as String?)?.trim().isNotEmpty == true)
          ? (rule.action['title'] as String).trim()
          : 'Budget threshold reached';
      final body =
          'Rule "${rule.name}": budget reached ${ratioPercent.toStringAsFixed(1)}% '
          '(threshold ${thresholdPercent.toStringAsFixed(0)}%).';
      await _repository.createLocalNotification(
        ownerId: ownerId,
        sourceEventId: '${rule.id}:$dedupKey',
        title: title,
        body: body,
      );
      await _repository.recordExecution(
        ownerId: ownerId,
        ruleId: rule.id,
        targetEntityType: 'budget',
        targetEntityId: budgetId,
        dedupKey: dedupKey,
        status: 'succeeded',
        summary: body,
      );
      succeeded++;
    }

    return (succeeded: succeeded, skipped: skipped, failed: 0);
  }

  Future<({int succeeded, int skipped, int failed})> _evaluateBillDueRule(
    String ownerId,
    AutomationRule rule,
    DateTime referenceNow,
  ) async {
    final db = await _dbManager.database;
    final daysBefore = (rule.condition['daysBeforeDue'] as num).toInt();
    final today = DateTime(referenceNow.year, referenceNow.month, referenceNow.day);
    final windowEnd = today.add(Duration(days: daysBefore));

    final billRows = await db.query(
      DatabaseTables.recurringTransactions,
      where: 'is_active = 1',
    );

    int succeeded = 0;
    int skipped = 0;

    for (final bill in billRows) {
      final accountId = bill['source_account_id'] as String?;
      if (accountId != null && accountId.isNotEmpty) {
        final acct = await db.query(
          DatabaseTables.accounts,
          columns: ['user_id'],
          where: 'id = ? AND is_deleted = 0',
          whereArgs: [accountId],
          limit: 1,
        );
        if (acct.isEmpty || acct.first['user_id'] != ownerId) continue;
      }

      final nextDueRaw = bill['next_execution_date'] as String?;
      if (nextDueRaw == null) continue;
      final parsedDue = DateTime.tryParse(nextDueRaw);
      if (parsedDue == null) continue;
      final dueDate = DateTime(parsedDue.year, parsedDue.month, parsedDue.day);
      if (dueDate.isBefore(today) || dueDate.isAfter(windowEnd)) continue;

      final billId = bill['id'] as String;
      final dueStr = nextDueRaw.substring(0, 10);
      final dedupKey = 'bill:$billId:$dueStr';
      if (await _repository.hasExecution(
        ownerId: ownerId,
        ruleId: rule.id,
        dedupKey: dedupKey,
      )) {
        skipped++;
        continue;
      }

      final title = ((rule.action['title'] as String?)?.trim().isNotEmpty == true)
          ? (rule.action['title'] as String).trim()
          : 'Upcoming bill reminder';
      final name = (bill['title'] as String?) ?? 'Bill';
      final body = 'Rule "${rule.name}": "$name" is due on $dueStr.';
      await _repository.createLocalNotification(
        ownerId: ownerId,
        sourceEventId: '${rule.id}:$dedupKey',
        title: title,
        body: body,
      );
      await _repository.recordExecution(
        ownerId: ownerId,
        ruleId: rule.id,
        targetEntityType: 'recurring_transaction',
        targetEntityId: billId,
        dedupKey: dedupKey,
        status: 'succeeded',
        summary: body,
      );
      succeeded++;
    }

    return (succeeded: succeeded, skipped: skipped, failed: 0);
  }
}
