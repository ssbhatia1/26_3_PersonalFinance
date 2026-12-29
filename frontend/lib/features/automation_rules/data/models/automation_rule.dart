import 'dart:convert';

class AutomationTriggerTypes {
  AutomationTriggerTypes._();

  static const String transactionCreated = 'transaction_created';
  static const String budgetThreshold = 'budget_threshold';
  static const String billDue = 'bill_due';

  static const List<String> all = [
    transactionCreated,
    budgetThreshold,
    billDue,
  ];

  static String label(String value) => switch (value) {
    transactionCreated => 'Transaction Created',
    budgetThreshold => 'Budget Threshold',
    billDue => 'Bill Due',
    _ => value,
  };
}

class AutomationActionTypes {
  AutomationActionTypes._();

  static const String assignCategory = 'assign_category';
  static const String createNotification = 'create_notification';
  static const String appendNote = 'append_note';

  static const List<String> all = [
    assignCategory,
    createNotification,
    appendNote,
  ];

  static String label(String value) => switch (value) {
    assignCategory => 'Assign Category',
    createNotification => 'Create Notification',
    appendNote => 'Append Note',
    _ => value,
  };
}

class AutomationRule {
  final String id;
  final String ownerId;
  final String name;
  final String triggerType;
  final Map<String, dynamic> condition;
  final String actionType;
  final Map<String, dynamic> action;
  final int priority;
  final bool enabled;
  final DateTime createdAt;
  final DateTime updatedAt;

  const AutomationRule({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.triggerType,
    required this.condition,
    required this.actionType,
    required this.action,
    required this.priority,
    required this.enabled,
    required this.createdAt,
    required this.updatedAt,
  });

  factory AutomationRule.fromMap(Map<String, dynamic> map) {
    return AutomationRule(
      id: map['id'] as String,
      ownerId: map['owner_id'] as String,
      name: map['name'] as String,
      triggerType: map['trigger_type'] as String,
      condition: jsonDecode(map['condition_json'] as String) as Map<String, dynamic>,
      actionType: map['action_type'] as String,
      action: jsonDecode(map['action_json'] as String) as Map<String, dynamic>,
      priority: (map['priority'] as num).toInt(),
      enabled: ((map['is_enabled'] as num?)?.toInt() ?? 1) == 1,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

class AutomationRuleExecution {
  final String id;
  final String ruleId;
  final String ownerId;
  final String targetEntityType;
  final String targetEntityId;
  final String dedupKey;
  final String status;
  final String summary;
  final String? errorMessage;
  final DateTime executedAt;

  const AutomationRuleExecution({
    required this.id,
    required this.ruleId,
    required this.ownerId,
    required this.targetEntityType,
    required this.targetEntityId,
    required this.dedupKey,
    required this.status,
    required this.summary,
    required this.errorMessage,
    required this.executedAt,
  });

  factory AutomationRuleExecution.fromMap(Map<String, dynamic> map) {
    return AutomationRuleExecution(
      id: map['id'] as String,
      ruleId: map['rule_id'] as String,
      ownerId: map['owner_id'] as String,
      targetEntityType: map['target_entity_type'] as String,
      targetEntityId: map['target_entity_id'] as String,
      dedupKey: map['dedup_key'] as String,
      status: map['status'] as String,
      summary: map['summary'] as String,
      errorMessage: map['error_message'] as String?,
      executedAt: DateTime.parse(map['executed_at'] as String),
    );
  }
}

class LocalNotificationItem {
  final String id;
  final String ownerId;
  final String sourceEventId;
  final String title;
  final String body;
  final String category;
  final bool isRead;
  final DateTime createdAt;

  const LocalNotificationItem({
    required this.id,
    required this.ownerId,
    required this.sourceEventId,
    required this.title,
    required this.body,
    required this.category,
    required this.isRead,
    required this.createdAt,
  });

  factory LocalNotificationItem.fromMap(Map<String, dynamic> map) {
    return LocalNotificationItem(
      id: map['id'] as String,
      ownerId: map['owner_id'] as String,
      sourceEventId: map['source_event_id'] as String,
      title: map['title'] as String,
      body: map['body'] as String,
      category: (map['category'] as String?) ?? 'automation',
      isRead: ((map['is_read'] as num?)?.toInt() ?? 0) == 1,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

class AutomationRunResult {
  final int evaluatedRules;
  final int succeededCount;
  final int skippedCount;
  final int failedCount;

  const AutomationRunResult({
    required this.evaluatedRules,
    required this.succeededCount,
    required this.skippedCount,
    required this.failedCount,
  });
}
