import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/support_services/data/models/support_request.dart';
import 'package:personal_finance/features/support_services/data/repositories/support_repository.dart';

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
      });

      final repo = SupportRepository(appDb);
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
    } finally {
      await appDb.close();
    }
  });
}
