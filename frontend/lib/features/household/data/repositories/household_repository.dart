import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../models/household_models.dart';

class HouseholdAccessException implements Exception {
  final String message;
  const HouseholdAccessException(this.message);

  @override
  String toString() => message;
}

class HouseholdRepository {
  static const String localSyncNotice =
      'Local-device foundation only. Cross-device cloud invitations and sync '
      'are pending Module #31 expansion. Personal accounts remain private '
      'unless explicitly shared.';

  final AppDatabase _dbManager;
  final _uuid = const Uuid();

  HouseholdRepository([AppDatabase? dbManager])
    : _dbManager = dbManager ?? AppDatabase.instance;

  Future<HouseholdDetail> createHousehold({
    required String actingUserId,
    required String name,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 120) {
      throw ArgumentError('Household name must be between 1 and 120 characters.');
    }
    final db = await _dbManager.database;
    final userRows = await db.query(
      DatabaseTables.users,
      columns: ['id', 'email'],
      where: 'id = ?',
      whereArgs: [actingUserId],
      limit: 1,
    );
    if (userRows.isEmpty) {
      throw const HouseholdAccessException('Signed-in user profile not found.');
    }

    final now = DateTime.now().toUtc().toIso8601String();
    final householdId = _uuid.v4();
    await db.transaction((txn) async {
      await txn.insert(DatabaseTables.households, {
        'id': householdId,
        'name': trimmed,
        'created_by_user_id': actingUserId,
        'created_at': now,
        'updated_at': now,
      });
      await txn.insert(DatabaseTables.householdMembers, {
        'id': _uuid.v4(),
        'household_id': householdId,
        'user_id': actingUserId,
        'role': HouseholdRoles.owner,
        'status': 'active',
        'invited_by_user_id': actingUserId,
        'invited_email': userRows.first['email'] as String?,
        'joined_at': now,
        'updated_at': now,
      });
    });

    return getHouseholdDetail(
      actingUserId: actingUserId,
      householdId: householdId,
    );
  }

  Future<List<Household>> listMyHouseholds(String actingUserId) async {
    final db = await _dbManager.database;
    final memberships = await db.query(
      DatabaseTables.householdMembers,
      where: "user_id = ? AND status = 'active'",
      whereArgs: [actingUserId],
    );
    if (memberships.isEmpty) return const [];

    final roleByHousehold = <String, String>{};
    for (final row in memberships) {
      roleByHousehold[row['household_id'] as String] = row['role'] as String;
    }
    final ids = roleByHousehold.keys.toList();
    final placeholders = List.filled(ids.length, '?').join(',');
    final householdRows = await db.query(
      DatabaseTables.households,
      where: 'id IN ($placeholders)',
      whereArgs: ids,
      orderBy: 'created_at DESC',
    );

    final results = <Household>[];
    for (final row in householdRows) {
      final id = row['id'] as String;
      final activeMembers = Sqflite.firstIntValue(
            await db.rawQuery(
              "SELECT COUNT(*) FROM ${DatabaseTables.householdMembers} "
              "WHERE household_id = ? AND status = 'active'",
              [id],
            ),
          ) ??
          0;
      final sharedAccounts = await _loadSharedAccounts(db, id);
      final totals = <String, double>{};
      for (final account in sharedAccounts) {
        totals[account.currencyCode] =
            (totals[account.currencyCode] ?? 0) + account.currentBalance;
      }
      results.add(
        Household(
          id: id,
          name: row['name'] as String,
          createdByUserId: row['created_by_user_id'] as String,
          myRole: roleByHousehold[id] ?? HouseholdRoles.viewer,
          activeMemberCount: activeMembers,
          sharedAccountCount: sharedAccounts.length,
          totalsByCurrency: totals,
          createdAt: DateTime.parse(row['created_at'] as String),
        ),
      );
    }
    return results;
  }

  Future<HouseholdDetail> getHouseholdDetail({
    required String actingUserId,
    required String householdId,
  }) async {
    final db = await _dbManager.database;
    final actor = await _requireActiveMember(db, actingUserId, householdId);

    final householdRows = await db.query(
      DatabaseTables.households,
      where: 'id = ?',
      whereArgs: [householdId],
      limit: 1,
    );
    if (householdRows.isEmpty) {
      throw const HouseholdAccessException('Household not found.');
    }
    final hRow = householdRows.first;

    final memberRows = await db.rawQuery(
      '''
      SELECT hm.id, hm.household_id, hm.user_id, hm.role, hm.status,
             hm.invited_email, hm.joined_at, u.full_name AS user_name
      FROM ${DatabaseTables.householdMembers} hm
      LEFT JOIN ${DatabaseTables.users} u ON u.id = hm.user_id
      WHERE hm.household_id = ?
      ORDER BY hm.joined_at ASC
      ''',
      [householdId],
    );
    final members = memberRows
        .map(
          (r) => HouseholdMember(
            id: r['id'] as String,
            householdId: r['household_id'] as String,
            userId: r['user_id'] as String,
            displayName: r['user_name'] as String?,
            invitedEmail: r['invited_email'] as String?,
            role: r['role'] as String,
            status: r['status'] as String,
            joinedAt: DateTime.parse(r['joined_at'] as String),
          ),
        )
        .toList();

    final sharedAccounts = await _loadSharedAccounts(db, householdId);
    final totals = <String, double>{};
    for (final account in sharedAccounts) {
      totals[account.currencyCode] =
          (totals[account.currencyCode] ?? 0) + account.currentBalance;
    }

    return HouseholdDetail(
      household: Household(
        id: hRow['id'] as String,
        name: hRow['name'] as String,
        createdByUserId: hRow['created_by_user_id'] as String,
        myRole: actor['role'] as String,
        activeMemberCount: members.where((m) => m.isActive).length,
        sharedAccountCount: sharedAccounts.length,
        totalsByCurrency: totals,
        createdAt: DateTime.parse(hRow['created_at'] as String),
      ),
      members: members,
      sharedAccounts: sharedAccounts,
      syncNotice: localSyncNotice,
    );
  }

  Future<void> addMemberByEmail({
    required String actingUserId,
    required String householdId,
    required String email,
    required String role,
  }) async {
    if (!HouseholdRoles.assignable.contains(role)) {
      throw ArgumentError('Invalid member role: $role');
    }
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty) {
      throw ArgumentError('Member email is required.');
    }

    final db = await _dbManager.database;
    final actor = await _requireActiveMember(db, actingUserId, householdId);
    final actorRole = actor['role'] as String;
    if (actorRole != HouseholdRoles.owner &&
        actorRole != HouseholdRoles.admin) {
      throw const HouseholdAccessException(
        'Only household owners or admins can add members.',
      );
    }

    final targetRows = await db.query(
      DatabaseTables.users,
      columns: ['id', 'email'],
      where: 'LOWER(email) = ?',
      whereArgs: [normalizedEmail],
      limit: 1,
    );
    if (targetRows.isEmpty) {
      throw const HouseholdAccessException(
        'No local profile matches that email. Remote invitations require cloud sync (pending Module #31).',
      );
    }
    final targetUserId = targetRows.first['id'] as String;
    final now = DateTime.now().toUtc().toIso8601String();

    final existing = await db.query(
      DatabaseTables.householdMembers,
      where: 'household_id = ? AND user_id = ?',
      whereArgs: [householdId, targetUserId],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      if (existing.first['role'] == HouseholdRoles.owner) {
        throw const HouseholdAccessException(
          'Cannot modify the household owner role.',
        );
      }
      await db.update(
        DatabaseTables.householdMembers,
        {'role': role, 'status': 'active', 'updated_at': now},
        where: 'id = ?',
        whereArgs: [existing.first['id']],
      );
    } else {
      await db.insert(DatabaseTables.householdMembers, {
        'id': _uuid.v4(),
        'household_id': householdId,
        'user_id': targetUserId,
        'role': role,
        'status': 'active',
        'invited_by_user_id': actingUserId,
        'invited_email': normalizedEmail,
        'joined_at': now,
        'updated_at': now,
      });
    }
  }

  Future<void> revokeMember({
    required String actingUserId,
    required String householdId,
    required String memberId,
  }) async {
    final db = await _dbManager.database;
    final actor = await _requireActiveMember(db, actingUserId, householdId);
    final actorRole = actor['role'] as String;

    final rows = await db.query(
      DatabaseTables.householdMembers,
      where: 'id = ? AND household_id = ?',
      whereArgs: [memberId, householdId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const HouseholdAccessException('Household member not found.');
    }
    final target = rows.first;
    if (target['role'] == HouseholdRoles.owner) {
      throw const HouseholdAccessException(
        'The household owner cannot be removed.',
      );
    }
    final isSelf = target['user_id'] == actingUserId;
    final isManager =
        actorRole == HouseholdRoles.owner || actorRole == HouseholdRoles.admin;
    if (!isSelf && !isManager) {
      throw const HouseholdAccessException(
        'Only owners, admins, or the member themselves can revoke membership.',
      );
    }

    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.update(
        DatabaseTables.householdMembers,
        {'status': 'revoked', 'updated_at': now},
        where: 'id = ?',
        whereArgs: [memberId],
      );
      await txn.update(
        DatabaseTables.householdAccountShares,
        {'revoked_at': now},
        where: 'household_id = ? AND owner_user_id = ? AND revoked_at IS NULL',
        whereArgs: [householdId, target['user_id']],
      );
    });
  }

  Future<void> shareAccount({
    required String actingUserId,
    required String householdId,
    required String accountId,
    required String permission,
  }) async {
    if (!HouseholdSharePermissions.all.contains(permission)) {
      throw ArgumentError('Invalid share permission: $permission');
    }
    final db = await _dbManager.database;
    await _requireActiveMember(db, actingUserId, householdId);

    final accountRows = await db.query(
      DatabaseTables.accounts,
      columns: ['id', 'user_id'],
      where: 'id = ? AND user_id = ? AND is_deleted = 0',
      whereArgs: [accountId, actingUserId],
      limit: 1,
    );
    if (accountRows.isEmpty) {
      throw const HouseholdAccessException(
        'Only accounts you own can be shared with this household.',
      );
    }

    final now = DateTime.now().toUtc().toIso8601String();
    final existing = await db.query(
      DatabaseTables.householdAccountShares,
      where: 'household_id = ? AND account_id = ?',
      whereArgs: [householdId, accountId],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      if (existing.first['owner_user_id'] != actingUserId) {
        throw const HouseholdAccessException(
          'Only the account owner can update sharing.',
        );
      }
      await db.update(
        DatabaseTables.householdAccountShares,
        {'permission': permission, 'revoked_at': null, 'shared_at': now},
        where: 'id = ?',
        whereArgs: [existing.first['id']],
      );
    } else {
      await db.insert(DatabaseTables.householdAccountShares, {
        'id': _uuid.v4(),
        'household_id': householdId,
        'account_id': accountId,
        'owner_user_id': actingUserId,
        'permission': permission,
        'shared_at': now,
        'revoked_at': null,
      });
    }
  }

  Future<void> revokeShare({
    required String actingUserId,
    required String householdId,
    required String shareId,
  }) async {
    final db = await _dbManager.database;
    final actor = await _requireActiveMember(db, actingUserId, householdId);
    final rows = await db.query(
      DatabaseTables.householdAccountShares,
      where: 'id = ? AND household_id = ?',
      whereArgs: [shareId, householdId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const HouseholdAccessException('Account share not found.');
    }
    final share = rows.first;
    final isOwner = share['owner_user_id'] == actingUserId;
    final isHouseholdOwner = actor['role'] == HouseholdRoles.owner;
    if (!isOwner && !isHouseholdOwner) {
      throw const HouseholdAccessException(
        'Only the account owner or household owner can revoke sharing.',
      );
    }
    await db.update(
      DatabaseTables.householdAccountShares,
      {'revoked_at': DateTime.now().toUtc().toIso8601String()},
      where: 'id = ?',
      whereArgs: [shareId],
    );
  }

  Future<List<HouseholdTransactionItem>> getSharedTransactions({
    required String actingUserId,
    required String householdId,
    int limit = 50,
  }) async {
    final db = await _dbManager.database;
    await _requireActiveMember(db, actingUserId, householdId);

    final rows = await db.rawQuery(
      '''
      SELECT t.id, t.source_account_id, t.type, t.amount, t.description, t.date,
             a.name AS account_name, a.currency AS account_currency, a.user_id AS owner_user_id
      FROM ${DatabaseTables.householdAccountShares} s
      INNER JOIN ${DatabaseTables.accounts} a
        ON a.id = s.account_id AND a.user_id = s.owner_user_id AND a.is_deleted = 0
      INNER JOIN ${DatabaseTables.transactions} t
        ON (t.source_account_id = s.account_id OR t.destination_account_id = s.account_id)
        AND t.is_deleted = 0
      WHERE s.household_id = ? AND s.revoked_at IS NULL
      ORDER BY t.date DESC
      LIMIT ?
      ''',
      [householdId, limit],
    );

    return rows
        .map(
          (r) => HouseholdTransactionItem(
            id: r['id'] as String,
            accountId: r['source_account_id'] as String,
            accountName: (r['account_name'] as String?) ?? '',
            ownerUserId: (r['owner_user_id'] as String?) ?? '',
            type: (r['type'] as String?) ?? 'expense',
            amount: (r['amount'] as num).toDouble(),
            currencyCode: ((r['account_currency'] as String?) ?? 'INR')
                .trim()
                .toUpperCase(),
            description: (r['description'] as String?) ?? '',
            date: DateTime.tryParse((r['date'] as String?) ?? '') ?? DateTime.now(),
          ),
        )
        .toList();
  }

  Future<Map<String, dynamic>> _requireActiveMember(
    Database db,
    String userId,
    String householdId,
  ) async {
    final rows = await db.query(
      DatabaseTables.householdMembers,
      where: "household_id = ? AND user_id = ? AND status = 'active'",
      whereArgs: [householdId, userId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const HouseholdAccessException(
        'Active membership in this household is required.',
      );
    }
    return rows.first;
  }

  Future<List<SharedHouseholdAccount>> _loadSharedAccounts(
    Database db,
    String householdId,
  ) async {
    final rows = await db.rawQuery(
      '''
      SELECT s.id AS share_id, s.household_id, s.account_id, s.owner_user_id,
             s.permission, s.shared_at,
             a.name, a.type, a.currency, a.current_balance
      FROM ${DatabaseTables.householdAccountShares} s
      INNER JOIN ${DatabaseTables.accounts} a
        ON a.id = s.account_id AND a.user_id = s.owner_user_id AND a.is_deleted = 0
      WHERE s.household_id = ? AND s.revoked_at IS NULL
      ORDER BY a.name ASC
      ''',
      [householdId],
    );
    return rows
        .map(
          (r) => SharedHouseholdAccount(
            shareId: r['share_id'] as String,
            householdId: r['household_id'] as String,
            accountId: r['account_id'] as String,
            ownerUserId: r['owner_user_id'] as String,
            accountName: (r['name'] as String?) ?? '',
            accountType: (r['type'] as String?) ?? '',
            currencyCode: ((r['currency'] as String?) ?? 'INR')
                .trim()
                .toUpperCase(),
            currentBalance: (r['current_balance'] as num).toDouble(),
            permission: (r['permission'] as String?) ?? HouseholdSharePermissions.view,
            sharedAt: DateTime.parse(r['shared_at'] as String),
          ),
        )
        .toList();
  }
}
