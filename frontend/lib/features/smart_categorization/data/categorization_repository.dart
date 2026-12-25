import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import 'categorization_rule.dart';

class CategorizationRepository {
  final AppDatabase _dbManager;
  CategorizationRepository([AppDatabase? dbManager])
    : _dbManager = dbManager ?? AppDatabase.instance;

  Future<List<CategorizationRule>> listRules(String ownerId) async {
    final db = await _dbManager.database;
    final maps = await db.query(
      DatabaseTables.categorizationRules,
      where: 'owner_id = ?',
      whereArgs: [ownerId],
      orderBy: 'priority DESC, keyword ASC',
    );
    return maps
        .map(
          (map) => CategorizationRule(
            id: map['id'] as String,
            ownerId: map['owner_id'] as String,
            keyword: map['keyword'] as String,
            categoryId: map['category_id'] as String,
            priority: map['priority'] as int,
            isActive: (map['is_active'] as int) == 1,
            createdAt: DateTime.parse(map['created_at'] as String),
            updatedAt: DateTime.parse(map['updated_at'] as String),
          ),
        )
        .toList();
  }

  Future<void> createRule({
    required String ownerId,
    required String keyword,
    required String categoryId,
  }) async {
    final db = await _dbManager.database;
    final now = DateTime.now().toIso8601String();
    await db.insert(DatabaseTables.categorizationRules, {
      'id': const Uuid().v4(),
      'owner_id': ownerId,
      'keyword': keyword.trim(),
      'category_id': categoryId,
      'priority': 100,
      'is_active': 1,
      'created_at': now,
      'updated_at': now,
    }, conflictAlgorithm: ConflictAlgorithm.fail);
  }
}
