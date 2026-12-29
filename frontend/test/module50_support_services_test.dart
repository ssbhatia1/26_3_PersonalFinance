import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/support_services/data/models/support_request.dart';
import 'package:personal_finance/features/support_services/data/repositories/support_repository.dart';
import 'package:personal_finance/features/support_services/presentation/providers/support_provider.dart';
import 'package:personal_finance/features/support_services/presentation/screens/support_services_screen.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('creates owner-scoped support drafts and sanitized diagnostics with zero secret leaks', () async {
    final appDb = AppDatabase.inMemory();
    try {
      final db = await appDb.database;
      const secretHash = 'SUPER_SECRET_PASSWORD_HASH_12345';
      const secretSession = 'SUPER_SECRET_SESSION_TOKEN_98765';
      const secretEmail = 'private-user@example.com';

      await db.insert(DatabaseTables.users, {
        'id': 'u1',
        'username': 'diaguser',
        'full_name': 'Diag User',
        'email': secretEmail,
        'password_hash': secretHash,
        'salt': 'salt_secret',
        'created_at': '2026-04-01T00:00:00Z',
        'updated_at': '2026-04-01T00:00:00Z',
      });
      await db.insert(DatabaseTables.userSessions, {
        'token': secretSession,
        'user_id': 'u1',
        'created_at': '2026-04-01T00:00:00Z',
        'expires_at': '2026-04-02T00:00:00Z',
      });

      await db.insert(DatabaseTables.users, {
        'id': 'u2',
        'username': 'otheruser',
        'full_name': 'Other User',
        'email': 'u2@example.com',
        'password_hash': 'hash2',
        'salt': 'salt2',
        'created_at': '2026-04-01T00:00:00Z',
        'updated_at': '2026-04-01T00:00:00Z',
      });
      await db.insert(DatabaseTables.accounts, {
        'id': 'acc_u2',
        'user_id': 'u2',
        'account_token': 'tok_u2',
        'name': 'U2 Bank',
        'type': 'bank',
        'currency': 'INR',
        'opening_balance': 100.0,
        'current_balance': 100.0,
        'status': 'active',
      });
      await db.insert(DatabaseTables.loans, {
        'id': 'loan_u2',
        'account_id': 'acc_u2',
        'borrower_lender_name': 'Private Lender',
        'loan_type': 'borrowed',
        'principal': 5000.0,
        'outstanding_balance': 4000.0,
        'start_date': '2026-04-01',
        'status': 'active',
      });

      final repo = SupportRepository(appDb);
      final u1Diagnostics = await repo.generateDiagnostics('u1');
      expect(u1Diagnostics.activeLoanCount, 0);
      final u2Diagnostics = await repo.generateDiagnostics('u2');
      expect(u2Diagnostics.activeLoanCount, 1);

      final req = await repo.createRequest(
        ownerId: 'u1',
        subject: 'Sync question',
        category: SupportCategories.bugReport,
        description: 'Need help reviewing integrity summary.',
        includeSanitizedDiagnostics: true,
      );

      expect(req.status, SupportStatuses.localDraft);
      expect(req.diagnosticSnapshotJson, isNotNull);
      expect(req.diagnosticSnapshotJson, contains('"sqliteIntegrityResult": "ok"'));
      expect(req.diagnosticSnapshotJson, isNot(contains(secretHash)));
      expect(req.diagnosticSnapshotJson, isNot(contains(secretSession)));
      expect(req.diagnosticSnapshotJson, isNot(contains(secretEmail)));

      final exported = await repo.exportRequestPackage(
        ownerId: 'u1',
        requestId: req.id,
      );
      expect(exported, contains(SupportStatuses.exportedForSupport));
      expect(exported, isNot(contains(secretHash)));
      expect(exported, isNot(contains(secretSession)));
      expect(exported, isNot(contains(secretEmail)));

      final u2List = await repo.listRequests('u2');
      expect(u2List, isEmpty);

      await expectLater(
        repo.exportRequestPackage(ownerId: 'u2', requestId: req.id),
        throwsStateError,
      );
      await repo.deleteRequest(ownerId: 'u2', requestId: req.id);
      expect(await repo.listRequests('u1'), hasLength(1));

      final noDiagReq = await repo.createRequest(
        ownerId: 'u1',
        subject: 'Billing question',
        category: SupportCategories.bugReport,
        description: 'Do not attach diagnostics.',
        includeSanitizedDiagnostics: false,
      );
      expect(noDiagReq.diagnosticSnapshotJson, isNull);
    } finally {
      await appDb.close();
    }
  });

  testWidgets('SupportServicesScreen renders local privacy notice and diagnostics', (
    tester,
  ) async {
    late AppDatabase appDb;
    late SupportRepository repo;
    late SupportNotifier notifier;

    await tester.runAsync(() async {
      appDb = AppDatabase.inMemory();
      final db = await appDb.database;
      await db.insert(DatabaseTables.users, {
        'id': 'u1',
        'username': 'ui_diag',
        'full_name': 'UI Diag',
        'email': 'ui@example.com',
        'password_hash': 'h',
        'salt': 's',
        'created_at': '2026-04-01T00:00:00Z',
        'updated_at': '2026-04-01T00:00:00Z',
      });
      repo = SupportRepository(appDb);
      notifier = SupportNotifier(repo, 'u1');
      await notifier.refresh();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(appDb),
          supportProvider.overrideWith((ref) => notifier),
        ],
        child: const MaterialApp(home: SupportServicesScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Support & Diagnostics'), findsOneWidget);
    expect(find.text('Local Data Integrity Diagnostics'), findsOneWidget);
    expect(find.text('Local Support Requests'), findsOneWidget);

    await tester.runAsync(() => appDb.close());
  });
}
