import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import 'automation_rule.dart';

class AutomationRepository {
  final AppDatabase _dbManager;
  AutomationRepository([AppDatabase? dbManager])
    : _dbManager = dbManager ?? AppDatabase.instance;

  Future<List<AutomationRule>> list(String ownerId) async {
    final db = await _dbManager.database;
    final maps = await db.query(
      DatabaseTables.automationRules,
      where: 'owner_id = ?',
      whereArgs: [ownerId],
      orderBy: 'created_at DESC',
    );
    return maps
        .map(
          (map) => AutomationRule(
            id: map['id'] as String,
            ownerId: map['owner_id'] as String,
            name: map['name'] as String,
            triggerType: map['trigger_type'] as String,
            threshold: (map['threshold'] as num).toDouble(),
            actionType: map['action_type'] as String,
            isActive: (map['is_active'] as int) == 1,
            createdAt: DateTime.parse(map['created_at'] as String),
          ),
        )
        .toList();
  }

  Future<AutomationRule> create({
    required String ownerId,
    required String name,
    required double threshold,
  }) async {
    final db = await _dbManager.database;
    final now = DateTime.now();
    final rule = AutomationRule(
      id: const Uuid().v4(),
      ownerId: ownerId,
      name: name,
      triggerType: 'expense_over',
      threshold: threshold,
      actionType: 'flag_for_review',
      isActive: true,
      createdAt: now,
    );
    await db.insert(DatabaseTables.automationRules, {
      'id': rule.id,
      'owner_id': ownerId,
      'name': name,
      'trigger_type': rule.triggerType,
      'threshold': threshold,
      'action_type': rule.actionType,
      'is_active': 1,
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.fail);
    return rule;
  }
}
