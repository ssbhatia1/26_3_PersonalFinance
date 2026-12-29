import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/automation_rules/data/models/automation_rule.dart';
import 'package:personal_finance/features/automation_rules/data/repositories/automation_rule_repository.dart';
import 'package:personal_finance/features/automation_rules/data/services/automation_engine_service.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<AppDatabase> seedDb() async {
    final appDb = AppDatabase.inMemory();
    final db = await appDb.database;
    const now = '2026-04-01T00:00:00.000Z';

    await db.insert(DatabaseTables.users, {
      'id': 'u1',
      'username': 'ruleuser',
      'full_name': 'Rule User',
      'email': 'rule@example.com',
      'password_hash': 'hash',
      'salt': 'salt',
      'created_at': now,
      'updated_at': now,
    });
    await db.insert(DatabaseTables.accounts, {
      'id': 'a1',
      'user_id': 'u1',
      'name': 'Checking',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 10000,
      'current_balance': 10000,
      'status': 'active',
      'is_deleted': 0,
      'account_token': 'tok1',
    });
    await db.insert(DatabaseTables.categories, {
      'id': 'cat_food',
      'name': 'Food',
      'type': 'expense',
      'icon': 'restaurant',
      'color': 0xFFFF0000,
    });
    await db.insert(DatabaseTables.transactions, {
      'id': 'tx1',
      'source_account_id': 'a1',
      'type': 'expense',
      'amount': 900,
      'date': '2026-04-10T10:00:00.000Z',
      'created_at': now,
      'updated_at': now,
      'description': 'Zomato Order',
      'status': 'completed',
      'is_deleted': 0,
    });
    await db.insert(DatabaseTables.budgets, {
      'id': 'b1',
      'owner_id': 'u1',
      'category_id': 'cat_food',
      'amount_limit': 1000,
      'period_type': 'monthly',
      'start_date': '2026-04-01',
      'end_date': '2026-04-30',
      'is_recurring': 1,
    });
    await db.insert(DatabaseTables.recurringTransactions, {
      'id': 'rec1',
      'title': 'Internet Bill',
      'type': 'expense',
      'amount': 799,
      'source_account_id': 'a1',
      'frequency': 'monthly',
      'start_date': '2026-04-01T00:00:00.000Z',
      'next_execution_date': '2026-04-12T00:00:00.000Z',
      'is_active': 1,
    });
    return appDb;
  }

  test('executes rules by priority, auto-categorizes, notifies, and deduplicates repeat runs', () async {
    final appDb = await seedDb();
    try {
      final repo = AutomationRuleRepository(appDb);
      final engine = AutomationEngineService(appDb, repo);

      await repo.createRule(
        ownerId: 'u1',
        name: 'Tag Zomato as Food',
        triggerType: AutomationTriggerTypes.transactionCreated,
        condition: {'descriptionContains': 'zomato'},
        actionType: AutomationActionTypes.assignCategory,
        action: {'categoryId': 'cat_food'},
        priority: 10,
      );
      await repo.createRule(
        ownerId: 'u1',
        name: 'Food Budget 80% Alert',
        triggerType: AutomationTriggerTypes.budgetThreshold,
        condition: {'thresholdPercent': 80, 'categoryId': 'cat_food'},
        actionType: AutomationActionTypes.createNotification,
        action: {'title': 'Food budget high'},
        priority: 20,
      );
      await repo.createRule(
        ownerId: 'u1',
        name: 'Bill Due 3 Days Alert',
        triggerType: AutomationTriggerTypes.billDue,
        condition: {'daysBeforeDue': 3},
        actionType: AutomationActionTypes.createNotification,
        action: {'title': 'Bill due soon'},
        priority: 30,
      );
      await repo.createRule(
        ownerId: 'u1',
        name: 'Disabled Rule',
        triggerType: AutomationTriggerTypes.transactionCreated,
        condition: {'descriptionContains': 'zomato'},
        actionType: AutomationActionTypes.appendNote,
        action: {'note': 'should not run'},
        priority: 40,
        enabled: false,
      );

      final firstRun = await engine.runAllRules(
        ownerId: 'u1',
        now: DateTime(2026, 4, 10),
      );
      expect(firstRun.evaluatedRules, 3);
      expect(firstRun.succeededCount, 3);
      expect(firstRun.failedCount, 0);

      final db = await appDb.database;
      final tx = await db.query(
        DatabaseTables.transactions,
        where: 'id = ?',
        whereArgs: ['tx1'],
      );
      expect(tx.single['category_id'], 'cat_food');
      expect(tx.single['notes'], isNull);

      final notifications = await repo.listLocalNotifications('u1');
      expect(notifications, hasLength(2));

      // Repeat run must deduplicate cleanly
      final secondRun = await engine.runAllRules(
        ownerId: 'u1',
        now: DateTime(2026, 4, 10),
      );
      expect(secondRun.succeededCount, 0);
      expect(secondRun.skippedCount, 3);
      expect(await repo.listLocalNotifications('u1'), hasLength(2));
    } finally {
      await appDb.close();
    }
  });

  test('isolates failed rule without aborting other rules', () async {
    final appDb = await seedDb();
    try {
      final repo = AutomationRuleRepository(appDb);
      final engine = AutomationEngineService(appDb, repo);

      await repo.createRule(
        ownerId: 'u1',
        name: 'Missing Category Rule',
        triggerType: AutomationTriggerTypes.transactionCreated,
        condition: {'descriptionContains': 'zomato'},
        actionType: AutomationActionTypes.assignCategory,
        action: {'categoryId': 'non_existent_cat'},
        priority: 1,
      );
      await repo.createRule(
        ownerId: 'u1',
        name: 'Valid Alert Rule',
        triggerType: AutomationTriggerTypes.billDue,
        condition: {'daysBeforeDue': 5},
        actionType: AutomationActionTypes.createNotification,
        action: {'title': 'Valid alert'},
        priority: 2,
      );

      final run = await engine.runAllRules(
        ownerId: 'u1',
        now: DateTime(2026, 4, 10),
      );
      expect(run.failedCount, 1);
      expect(run.succeededCount, 1);
    } finally {
      await appDb.close();
    }
  });
}
