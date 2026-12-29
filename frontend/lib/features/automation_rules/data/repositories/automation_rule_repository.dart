import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../models/automation_rule.dart';

class AutomationRuleRepository {
  final AppDatabase _dbManager;
  final _uuid = const Uuid();

  AutomationRuleRepository([AppDatabase? dbManager])
    : _dbManager = dbManager ?? AppDatabase.instance;

  Future<List<AutomationRule>> listRules(
    String ownerId, {
    bool enabledOnly = false,
  }) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.automationRules,
      where: enabledOnly ? 'owner_id = ? AND is_enabled = 1' : 'owner_id = ?',
      whereArgs: [ownerId],
      orderBy: 'priority ASC, created_at ASC',
    );
    return rows.map(AutomationRule.fromMap).toList();
  }

  Future<AutomationRule> createRule({
    required String ownerId,
    required String name,
    required String triggerType,
    required Map<String, dynamic> condition,
    required String actionType,
    required Map<String, dynamic> action,
    int priority = 100,
    bool enabled = true,
  }) async {
    validateRuleInput(
      name: name,
      triggerType: triggerType,
      condition: condition,
      actionType: actionType,
      action: action,
    );
    final db = await _dbManager.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final id = _uuid.v4();
    await db.insert(DatabaseTables.automationRules, {
      'id': id,
      'owner_id': ownerId,
      'name': name.trim(),
      'trigger_type': triggerType,
      'condition_json': jsonEncode(condition),
      'action_type': actionType,
      'action_json': jsonEncode(action),
      'priority': priority,
      'is_enabled': enabled ? 1 : 0,
      'created_at': now,
      'updated_at': now,
    });
    final row = await db.query(
      DatabaseTables.automationRules,
      where: 'id = ? AND owner_id = ?',
      whereArgs: [id, ownerId],
      limit: 1,
    );
    return AutomationRule.fromMap(row.first);
  }

  Future<void> setRuleEnabled({
    required String ownerId,
    required String ruleId,
    required bool enabled,
  }) async {
    final db = await _dbManager.database;
    await db.update(
      DatabaseTables.automationRules,
      {
        'is_enabled': enabled ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ? AND owner_id = ?',
      whereArgs: [ruleId, ownerId],
    );
  }

  Future<void> deleteRule({
    required String ownerId,
    required String ruleId,
  }) async {
    final db = await _dbManager.database;
    await db.delete(
      DatabaseTables.automationRules,
      where: 'id = ? AND owner_id = ?',
      whereArgs: [ruleId, ownerId],
    );
  }

  Future<bool> hasExecution({
    required String ownerId,
    required String ruleId,
    required String dedupKey,
  }) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.automationRuleExecutions,
      columns: ['id'],
      where: 'owner_id = ? AND rule_id = ? AND dedup_key = ?',
      whereArgs: [ownerId, ruleId, dedupKey],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> recordExecution({
    required String ownerId,
    required String ruleId,
    required String targetEntityType,
    required String targetEntityId,
    required String dedupKey,
    required String status,
    required String summary,
    String? errorMessage,
  }) async {
    final db = await _dbManager.database;
    await db.insert(
      DatabaseTables.automationRuleExecutions,
      {
        'id': _uuid.v4(),
        'rule_id': ruleId,
        'owner_id': ownerId,
        'target_entity_type': targetEntityType,
        'target_entity_id': targetEntityId,
        'dedup_key': dedupKey,
        'status': status,
        'summary': summary,
        'error_message': errorMessage,
        'executed_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<List<AutomationRuleExecution>> listExecutions(
    String ownerId, {
    int limit = 100,
  }) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.automationRuleExecutions,
      where: 'owner_id = ?',
      whereArgs: [ownerId],
      orderBy: 'executed_at DESC',
      limit: limit,
    );
    return rows.map(AutomationRuleExecution.fromMap).toList();
  }

  Future<void> createLocalNotification({
    required String ownerId,
    required String sourceEventId,
    required String title,
    required String body,
    String category = 'automation',
  }) async {
    final db = await _dbManager.database;
    await db.insert(
      DatabaseTables.localNotifications,
      {
        'id': _uuid.v4(),
        'owner_id': ownerId,
        'source_event_id': sourceEventId,
        'title': title.trim().isEmpty ? 'Automation Alert' : title.trim(),
        'body': body.length > 1000 ? body.substring(0, 1000) : body,
        'category': category,
        'is_read': 0,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<List<LocalNotificationItem>> listLocalNotifications(
    String ownerId, {
    int limit = 50,
  }) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.localNotifications,
      where: 'owner_id = ?',
      whereArgs: [ownerId],
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(LocalNotificationItem.fromMap).toList();
  }

  Future<void> markNotificationRead({
    required String ownerId,
    required String notificationId,
  }) async {
    final db = await _dbManager.database;
    await db.update(
      DatabaseTables.localNotifications,
      {'is_read': 1},
      where: 'id = ? AND owner_id = ?',
      whereArgs: [notificationId, ownerId],
    );
  }

  static void validateRuleInput({
    required String name,
    required String triggerType,
    required Map<String, dynamic> condition,
    required String actionType,
    required Map<String, dynamic> action,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 120) {
      throw ArgumentError('Rule name must be between 1 and 120 characters.');
    }
    if (!AutomationTriggerTypes.all.contains(triggerType)) {
      throw ArgumentError('Unsupported trigger type: $triggerType');
    }
    if (!AutomationActionTypes.all.contains(actionType)) {
      throw ArgumentError('Unsupported action type: $actionType');
    }
    if (triggerType == AutomationTriggerTypes.budgetThreshold) {
      final threshold = condition['thresholdPercent'];
      if (threshold is! num || threshold <= 0 || threshold > 500) {
        throw ArgumentError('Budget thresholdPercent must be between 1 and 500.');
      }
    }
    if (triggerType == AutomationTriggerTypes.billDue) {
      final days = condition['daysBeforeDue'];
      if (days is! num || days < 0 || days > 90) {
        throw ArgumentError('Bill daysBeforeDue must be between 0 and 90.');
      }
    }
    if (actionType == AutomationActionTypes.assignCategory) {
      if (triggerType != AutomationTriggerTypes.transactionCreated) {
        throw ArgumentError(
          'assign_category can only be used with transaction_created rules.',
        );
      }
      final categoryId = (action['categoryId'] as String?)?.trim() ?? '';
      if (categoryId.isEmpty) {
        throw ArgumentError('assign_category requires a categoryId.');
      }
    }
    if (actionType == AutomationActionTypes.appendNote) {
      if (triggerType != AutomationTriggerTypes.transactionCreated) {
        throw ArgumentError(
          'append_note can only be used with transaction_created rules.',
        );
      }
      final noteText = (action['note'] as String?)?.trim() ?? '';
      if (noteText.isEmpty) {
        throw ArgumentError('append_note requires non-empty note text.');
      }
    }
    if (actionType == AutomationActionTypes.createNotification) {
      final title = (action['title'] as String?)?.trim() ?? '';
      if (title.isEmpty) {
        throw ArgumentError('create_notification requires a title.');
      }
    }
  }
}
