import 'package:sqflite/sqflite.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../../core/sync/sync_outbox_repository.dart';
import '../models/category.dart';

class CategoryRepository {
  final AppDatabase _dbManager;
  final SyncOutboxRepository _syncOutbox;

  CategoryRepository([
    AppDatabase? dbManager,
    SyncOutboxRepository? syncOutboxRepository,
  ])  : _dbManager = dbManager ?? AppDatabase.instance,
        _syncOutbox = syncOutboxRepository ?? const SyncOutboxRepository();

  Future<List<Category>> getAllCategories({String? type}) async {
    final db = await _dbManager.database;
    final where = (type != null && type != 'all') ? 'type = ?' : null;
    final whereArgs = (type != null && type != 'all') ? [type] : null;

    final maps = await db.query(
      DatabaseTables.categories,
      where: where,
      whereArgs: whereArgs,
      orderBy: 'name ASC',
    );
    return maps.map((m) => Category.fromMap(m)).toList();
  }

  Future<void> createCategory(Category category, {String? ownerId}) async {
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      final existing = await txn.query(
        DatabaseTables.categories,
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [category.id],
        limit: 1,
      );
      await txn.insert(
        DatabaseTables.categories,
        category.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      final effectiveOwner = await _resolveSyncOwner(txn, ownerId);
      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: effectiveOwner,
        entityType: 'category',
        entityId: category.id,
        operation: existing.isEmpty ? 'create' : 'update',
        payload: _categorySyncPayload(category),
      );
    });
  }

  Future<void> updateCategory(Category category, {String? ownerId}) async {
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      final updatedCount = await txn.update(
        DatabaseTables.categories,
        category.toMap(),
        where: 'id = ?',
        whereArgs: [category.id],
      );
      if (updatedCount == 0) return;

      final effectiveOwner = await _resolveSyncOwner(txn, ownerId);
      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: effectiveOwner,
        entityType: 'category',
        entityId: category.id,
        operation: 'update',
        payload: _categorySyncPayload(category),
      );
    });
  }

  Future<int> getCategoryTransactionCount(String categoryId) async {
    final db = await _dbManager.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM ${DatabaseTables.transactions} WHERE category_id = ? AND is_deleted = 0',
      [categoryId],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<void> deleteCategory(String id, {String? ownerId}) async {
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      final existing = await txn.query(
        DatabaseTables.categories,
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (existing.isEmpty) return;

      final deleted = await txn.delete(
        DatabaseTables.categories,
        where: 'id = ?',
        whereArgs: [id],
      );
      if (deleted == 0) return;

      final effectiveOwner = await _resolveSyncOwner(txn, ownerId);
      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: effectiveOwner,
        entityType: 'category',
        entityId: id,
        operation: 'delete',
        payload: {'id': id},
      );
    });
  }

  Future<String?> _resolveSyncOwner(Transaction txn, String? explicitOwner) async {
    if (explicitOwner != null && explicitOwner.isNotEmpty) {
      return explicitOwner;
    }
    final links = await txn.query(
      'sync_account_links',
      columns: ['local_owner_id'],
      limit: 2,
    );
    if (links.length == 1) {
      return links.single['local_owner_id'] as String?;
    }
    return null;
  }

  Map<String, Object?> _categorySyncPayload(Category category) => {
        'id': category.id,
        'name': category.name,
        'type': category.type,
        'icon': category.icon,
        'color': category.color,
        'parentId': category.parentId,
      };
}
