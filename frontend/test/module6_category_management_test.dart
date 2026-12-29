import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/categories/data/models/category.dart';
import 'package:personal_finance/features/categories/data/repositories/category_repository.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<AppDatabase> seedOwnerAndLink() async {
    final appDb = AppDatabase.inMemory();
    final db = await appDb.database;
    const now = '2026-12-28T00:00:00.000Z';
    await db.insert(DatabaseTables.users, {
      'id': 'u1',
      'username': 'cat_u1',
      'full_name': 'Category Owner',
      'email': 'u1@cat.test',
      'password_hash': 'h1',
      'salt': 's1',
      'created_at': now,
      'updated_at': now,
    });
    await db.insert('devices', {
      'id': 'dev_1',
      'owner_id': 'u1',
      'platform': 'windows',
      'display_name': 'Test PC',
      'created_at': now,
    });
    await db.insert('sync_account_links', {
      'local_owner_id': 'u1',
      'remote_owner_id': 'remote_u1',
      'device_id': 'dev_1',
      'last_pulled_revision': 0,
      'linked_at': now,
      'updated_at': now,
    });
    return appDb;
  }

  test('validates names, types, uniqueness, parent existence, and hierarchy cycles', () async {
    final appDb = await seedOwnerAndLink();
    try {
      final repo = CategoryRepository(appDb);

      await expectLater(
        repo.createCategory(
          const Category(
            id: 'c_bad',
            name: '   ',
            type: 'expense',
            icon: 'icon',
            color: '#FF0000',
          ),
        ),
        throwsArgumentError,
      );

      await expectLater(
        repo.createCategory(
          const Category(
            id: 'c_bad_type',
            name: 'Invalid',
            type: 'crypto',
            icon: 'icon',
            color: '#FF0000',
          ),
        ),
        throwsArgumentError,
      );

      await repo.createCategory(
        const Category(
          id: 'c_parent',
          name: 'Food',
          type: 'expense',
          icon: 'restaurant',
          color: '#FF5722',
        ),
        ownerId: 'u1',
      );

      // Duplicate (case-insensitive name + same type) rejected
      await expectLater(
        repo.createCategory(
          const Category(
            id: 'c_dup',
            name: ' food ',
            type: 'expense',
            icon: 'restaurant',
            color: '#FF5722',
          ),
          ownerId: 'u1',
        ),
        throwsStateError,
      );

      // Missing parent rejected
      await expectLater(
        repo.createCategory(
          const Category(
            id: 'c_orphan',
            name: 'Dining',
            type: 'expense',
            icon: 'dining',
            color: '#FF5722',
            parentId: 'missing_parent',
          ),
        ),
        throwsArgumentError,
      );

      // Self-parenting rejected
      await expectLater(
        repo.updateCategory(
          const Category(
            id: 'c_parent',
            name: 'Food',
            type: 'expense',
            icon: 'restaurant',
            color: '#FF5722',
            parentId: 'c_parent',
          ),
        ),
        throwsArgumentError,
      );

      // Cycle detection (c_child -> c_parent, then c_parent -> c_child)
      await repo.createCategory(
        const Category(
          id: 'c_child',
          name: 'Groceries',
          type: 'expense',
          icon: 'cart',
          color: '#FF5722',
          parentId: 'c_parent',
        ),
        ownerId: 'u1',
      );
      await expectLater(
        repo.updateCategory(
          const Category(
            id: 'c_parent',
            name: 'Food',
            type: 'expense',
            icon: 'restaurant',
            color: '#FF5722',
            parentId: 'c_child',
          ),
        ),
        throwsArgumentError,
      );
    } finally {
      await appDb.close();
    }
  });

  test('protects child-parent and referenced categories from deletion, and queues tombstone when unreferenced', () async {
    final appDb = await seedOwnerAndLink();
    try {
      final db = await appDb.database;
      final repo = CategoryRepository(appDb);

      await db.insert(DatabaseTables.accounts, {
        'id': 'acc1',
        'user_id': 'u1',
        'account_token': 'tok1',
        'name': 'Main Bank',
        'type': 'bank',
        'currency': 'INR',
        'opening_balance': 5000.0,
        'current_balance': 5000.0,
        'status': 'active',
        'is_deleted': 0,
      });

      await repo.createCategory(
        const Category(
          id: 'c_parent',
          name: 'Utilities',
          type: 'expense',
          icon: 'bolt',
          color: '#2196F3',
        ),
        ownerId: 'u1',
      );
      await repo.createCategory(
        const Category(
          id: 'c_child',
          name: 'Internet',
          type: 'expense',
          icon: 'wifi',
          color: '#2196F3',
          parentId: 'c_parent',
        ),
        ownerId: 'u1',
      );

      // Cannot delete parent while child exists
      await expectLater(
        repo.deleteCategory('c_parent', ownerId: 'u1'),
        throwsStateError,
      );

      // Reference child in a transaction -> cannot delete child
      await db.insert(DatabaseTables.transactions, {
        'id': 'tx1',
        'source_account_id': 'acc1',
        'category_id': 'c_child',
        'type': 'expense',
        'amount': 500.0,
        'date': '2026-12-20T10:00:00.000Z',
        'description': 'Fiber Bill',
        'status': 'completed',
        'created_at': '2026-12-20T10:00:00.000Z',
        'updated_at': '2026-12-20T10:00:00.000Z',
        'is_deleted': 0,
      });
      await expectLater(
        repo.deleteCategory('c_child', ownerId: 'u1'),
        throwsStateError,
      );

      // Reference another category in a budget -> cannot delete
      await repo.createCategory(
        const Category(
          id: 'c_budgeted',
          name: 'Travel',
          type: 'expense',
          icon: 'flight',
          color: '#9C27B0',
        ),
        ownerId: 'u1',
      );
      await db.insert(DatabaseTables.budgets, {
        'id': 'b1',
        'owner_id': 'u1',
        'category_id': 'c_budgeted',
        'amount_limit': 2000.0,
        'period_type': 'monthly',
        'start_date': '2026-12-01',
        'end_date': '2026-12-31',
        'is_deleted': 0,
      });
      await expectLater(
        repo.deleteCategory('c_budgeted', ownerId: 'u1'),
        throwsStateError,
      );

      // Unreferenced category deletes cleanly and enqueues tombstone
      await repo.createCategory(
        const Category(
          id: 'c_free',
          name: 'Unused Cat',
          type: 'expense',
          icon: 'label',
          color: '#607D8B',
        ),
        ownerId: 'u1',
      );
      await repo.deleteCategory('c_free', ownerId: 'u1');

      final remaining = await repo.getAllCategories();
      expect(remaining.any((c) => c.id == 'c_free'), isFalse);

      final outbox = await db.query(
        'sync_outbox',
        where: "entity_type = 'category' AND entity_id = 'c_free' AND operation = 'delete'",
      );
      expect(outbox, hasLength(1));
    } finally {
      await appDb.close();
    }
  });
}
