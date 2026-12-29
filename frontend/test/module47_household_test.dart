import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/household/data/models/household_models.dart';
import 'package:personal_finance/features/household/data/repositories/household_repository.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<AppDatabase> seedDb() async {
    final appDb = AppDatabase.inMemory();
    final db = await appDb.database;
    final now = '2026-04-01T00:00:00.000Z';

    for (final id in ['u1', 'u2', 'u3']) {
      await db.insert(DatabaseTables.users, {
        'id': id,
        'username': id,
        'full_name': 'User $id',
        'email': '$id@example.com',
        'password_hash': 'hash_$id',
        'salt': 'salt_$id',
        'created_at': now,
        'updated_at': now,
      });
    }

    await db.insert(DatabaseTables.accounts, {
      'id': 'a1_shared',
      'user_id': 'u1',
      'name': 'U1 Shared INR',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 1000,
      'current_balance': 1000,
      'status': 'active',
      'is_deleted': 0,
      'account_token': 'tok1',
    });
    await db.insert(DatabaseTables.accounts, {
      'id': 'a1_private',
      'user_id': 'u1',
      'name': 'U1 Private Secret',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 99999,
      'current_balance': 99999,
      'status': 'active',
      'is_deleted': 0,
      'account_token': 'tok2',
    });
    await db.insert(DatabaseTables.accounts, {
      'id': 'a2_usd',
      'user_id': 'u2',
      'name': 'U2 Shared USD',
      'type': 'bank',
      'currency': 'USD',
      'opening_balance': 250,
      'current_balance': 250,
      'status': 'active',
      'is_deleted': 0,
      'account_token': 'tok3',
    });

    await db.insert(DatabaseTables.transactions, {
      'id': 'tx_shared',
      'source_account_id': 'a1_shared',
      'type': 'expense',
      'amount': 200,
      'date': '2026-04-02T00:00:00Z',
      'created_at': now,
      'updated_at': now,
      'description': 'Groceries',
      'status': 'completed',
      'is_deleted': 0,
    });
    await db.insert(DatabaseTables.transactions, {
      'id': 'tx_private',
      'source_account_id': 'a1_private',
      'type': 'expense',
      'amount': 5555,
      'date': '2026-04-02T00:00:00Z',
      'created_at': now,
      'updated_at': now,
      'description': 'Private Expense',
      'status': 'completed',
      'is_deleted': 0,
    });

    return appDb;
  }

  test('enforces active membership, explicit account sharing, and currency separation', () async {
    final appDb = await seedDb();
    try {
      final repo = HouseholdRepository(appDb);
      final created = await repo.createHousehold(
        actingUserId: 'u1',
        name: 'Family Budget',
      );
      final hid = created.household.id;

      await repo.addMemberByEmail(
        actingUserId: 'u1',
        householdId: hid,
        email: 'u2@example.com',
        role: HouseholdRoles.contributor,
      );

      await repo.shareAccount(
        actingUserId: 'u1',
        householdId: hid,
        accountId: 'a1_shared',
        permission: HouseholdSharePermissions.view,
      );
      await repo.shareAccount(
        actingUserId: 'u2',
        householdId: hid,
        accountId: 'a2_usd',
        permission: HouseholdSharePermissions.view,
      );

      final detail = await repo.getHouseholdDetail(
        actingUserId: 'u2',
        householdId: hid,
      );
      expect(detail.household.activeMemberCount, 2);
      expect(detail.sharedAccounts, hasLength(2));
      expect(detail.household.totalsByCurrency['INR'], 1000);
      expect(detail.household.totalsByCurrency['USD'], 250);

      // Private account and private transaction must NEVER appear
      final txs = await repo.getSharedTransactions(
        actingUserId: 'u2',
        householdId: hid,
      );
      expect(txs.map((t) => t.id).toList(), ['tx_shared']);

      // Non-member u3 is rejected
      await expectLater(
        repo.getHouseholdDetail(actingUserId: 'u3', householdId: hid),
        throwsA(isA<HouseholdAccessException>()),
      );

      // u2 cannot share u1's private account
      await expectLater(
        repo.shareAccount(
          actingUserId: 'u2',
          householdId: hid,
          accountId: 'a1_private',
          permission: HouseholdSharePermissions.view,
        ),
        throwsA(isA<HouseholdAccessException>()),
      );

      // Revoking u2 removes u2's membership AND automatically revokes u2's shared account
      final u2Member = detail.members.firstWhere((m) => m.userId == 'u2');
      await repo.revokeMember(
        actingUserId: 'u1',
        householdId: hid,
        memberId: u2Member.id,
      );
      final afterRevoke = await repo.getHouseholdDetail(
        actingUserId: 'u1',
        householdId: hid,
      );
      expect(afterRevoke.household.activeMemberCount, 1);
      expect(afterRevoke.sharedAccounts.map((a) => a.accountId).toList(), ['a1_shared']);
    } finally {
      await appDb.close();
    }
  });
}
