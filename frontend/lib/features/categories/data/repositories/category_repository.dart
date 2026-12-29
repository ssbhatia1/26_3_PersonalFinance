import 'package:sqflite/sqflite.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../../core/sync/sync_outbox_repository.dart';
import '../models/category.dart';

class CategoryRepository {
  static const Set<String> allowedTypes = {'income', 'expense', 'transfer'};

  final AppDatabase _dbManager;
  final SyncOutboxRepository _syncOutbox;

  CategoryRepository([
    AppDatabase? dbManager,
    SyncOutboxRepository? syncOutboxRepository,
  ]) : _dbManager = dbManager ?? AppDatabase.instance,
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
    final normalized = _normalizeAndValidateBasic(category);
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      await _validateParentHierarchy(
        txn,
        categoryId: normalized.id,
        parentId: normalized.parentId,
        allowMissingParent: ownerId != null && ownerId.isNotEmpty,
      );
      await _ensureUniqueNameAndType(
        txn,
        name: normalized.name,
        type: normalized.type,
        excludingId: normalized.id,
      );

      final existing = await txn.query(
        DatabaseTables.categories,
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [normalized.id],
        limit: 1,
      );
      await txn.insert(
        DatabaseTables.categories,
        normalized.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      final effectiveOwner = await _resolveSyncOwner(txn, ownerId);
      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: effectiveOwner,
        entityType: 'category',
        entityId: normalized.id,
        operation: existing.isEmpty ? 'create' : 'update',
        payload: _categorySyncPayload(normalized),
      );
    });
  }

  Future<void> updateCategory(Category category, {String? ownerId}) async {
    final normalized = _normalizeAndValidateBasic(category);
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      await _validateParentHierarchy(
        txn,
        categoryId: normalized.id,
        parentId: normalized.parentId,
      );
      await _ensureUniqueNameAndType(
        txn,
        name: normalized.name,
        type: normalized.type,
        excludingId: normalized.id,
      );

      final updatedCount = await txn.update(
        DatabaseTables.categories,
        normalized.toMap(),
        where: 'id = ?',
        whereArgs: [normalized.id],
      );
      if (updatedCount == 0) return;

      final effectiveOwner = await _resolveSyncOwner(txn, ownerId);
      await _syncOutbox.enqueueLinkedMutation(
        transaction: txn,
        localOwnerId: effectiveOwner,
        entityType: 'category',
        entityId: normalized.id,
        operation: 'update',
        payload: _categorySyncPayload(normalized),
      );
    });
  }

  Future<int> getCategoryTransactionCount(String categoryId) async {
    final db = await _dbManager.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM ${DatabaseTables.transactions} '
      'WHERE category_id = ? AND is_deleted = 0',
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

      final childCount = Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM ${DatabaseTables.categories} WHERE parent_id = ?',
              [id],
            ),
          ) ??
          0;
      if (childCount > 0) {
        throw StateError(
          'Category has child categories and cannot be deleted.',
        );
      }

      if (await _hasFinancialReferences(txn, id)) {
        throw StateError(
          'Category is referenced by existing financial records and cannot be deleted.',
        );
      }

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

  Category _normalizeAndValidateBasic(Category category) {
    final name = category.name.trim();
    if (name.isEmpty || name.length > 100) {
      throw ArgumentError('Category name must be between 1 and 100 characters.');
    }
    final type = category.type.trim().toLowerCase();
    if (!allowedTypes.contains(type)) {
      throw ArgumentError('Category type must be income, expense, or transfer.');
    }
    final parentId = category.parentId?.trim();
    return Category(
      id: category.id,
      name: name,
      type: type,
      icon: category.icon,
      color: category.color,
      parentId: (parentId == null || parentId.isEmpty) ? null : parentId,
    );
  }

  Future<void> _validateParentHierarchy(
    Transaction txn, {
    required String categoryId,
    required String? parentId,
    bool allowMissingParent = false,
  }) async {
    if (parentId == null) return;
    if (parentId == categoryId) {
      throw ArgumentError('A category cannot be its own parent.');
    }
    String? ancestorId = parentId;
    final visited = <String>{};
    while (ancestorId != null) {
      if (ancestorId == categoryId) {
        throw ArgumentError('Category hierarchy cannot contain a cycle.');
      }
      if (!visited.add(ancestorId)) {
        throw ArgumentError('Existing category hierarchy contains a cycle.');
      }
      final rows = await txn.query(
        DatabaseTables.categories,
        columns: ['id', 'parent_id'],
        where: 'id = ?',
        whereArgs: [ancestorId],
        limit: 1,
      );
      if (rows.isEmpty) {
        if (allowMissingParent) return;
        throw ArgumentError('Parent category "$ancestorId" was not found.');
      }
      ancestorId = (rows.first['parent_id'] as String?)?.trim();
      if (ancestorId != null && ancestorId.isEmpty) {
        ancestorId = null;
      }
    }
  }

  Future<void> _ensureUniqueNameAndType(
    Transaction txn, {
    required String name,
    required String type,
    required String excludingId,
  }) async {
    final rows = await txn.query(
      DatabaseTables.categories,
      columns: ['id'],
      where: 'LOWER(TRIM(name)) = LOWER(?) AND type = ? AND id != ?',
      whereArgs: [name, type, excludingId],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      throw StateError('A category with this name and type already exists.');
    }
  }

  Future<bool> _hasFinancialReferences(
    Transaction txn,
    String categoryId,
  ) async {
    final queries = <(String table, String where)>[
      (DatabaseTables.transactions, 'category_id = ? AND is_deleted = 0'),
      (DatabaseTables.budgets, 'category_id = ? AND is_deleted = 0'),
      (DatabaseTables.recurringTransactions, 'category_id = ?'),
      (DatabaseTables.paymentRecords, 'category_id = ?'),
      (DatabaseTables.taxCategoryTags, 'category_id = ?'),
    ];
    for (final (table, where) in queries) {
      final exists = await txn.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
        [table],
      );
      if (exists.isEmpty) continue;
      final count = Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM $table WHERE $where',
              [categoryId],
            ),
          ) ??
          0;
      if (count > 0) return true;
    }
    return false;
  }

  Future<String?> _resolveSyncOwner(
    Transaction txn,
    String? explicitOwner,
  ) async {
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
