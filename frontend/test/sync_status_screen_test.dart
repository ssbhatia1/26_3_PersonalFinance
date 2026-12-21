import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/sync/backend_session_storage.dart';
import 'package:personal_finance/core/sync/sync_outbox_repository.dart';
import 'package:personal_finance/features/authentication/data/session_token_storage.dart';
import 'package:personal_finance/features/synchronization/presentation/screens/sync_status_screen.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';

class _FakeSessionTokenStorage implements SessionTokenStorage {
  @override
  Future<void> delete() async {}

  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String token) async {}
}

void main() {
  testWidgets(
    'SyncStatusScreen displays local-first status, unsupported blocked rows, and conflict controls',
    (tester) async {
      late AppDatabase dbManager;
      await tester.runAsync(() async {
        dbManager = AppDatabase.inMemory();
        final db = await dbManager.database;
        await db.insert('devices', {
          'id': 'dev-ui-1',
          'owner_id': 'usr_demo_primary',
          'platform': 'windows',
          'created_at': '2026-12-10T00:00:00Z',
        });
        await db.insert('sync_account_links', {
          'local_owner_id': 'usr_demo_primary',
          'remote_owner_id': 'remote-owner-ui',
          'device_id': 'dev-ui-1',
          'linked_at': '2026-12-10T00:00:00Z',
          'updated_at': '2026-12-10T00:00:00Z',
        });
        await db.transaction((txn) async {
          await const SyncOutboxRepository().enqueueMutation(
            transaction: txn,
            ownerId: 'usr_demo_primary',
            deviceId: 'dev-ui-1',
            entityType: 'loan',
            entityId: 'loan_ui_1',
            operation: 'create',
            payload: {'id': 'loan_ui_1'},
          );
        });
        await db.update(
          'sync_outbox',
          {'status': 'blocked', 'last_error_code': 'UNSUPPORTED_ENTITY'},
        );
      });

      final memSessionStorage = InMemoryBackendSessionStorage();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(dbManager),
            backendSessionStorageProvider.overrideWithValue(memSessionStorage),
            sessionTokenStorageProvider.overrideWithValue(_FakeSessionTokenStorage()),
          ],
          child: const MaterialApp(home: SyncStatusScreen()),
        ),
      );

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Local-first mode'), findsOneWidget);
      expect(find.text('Blocked unsupported records'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Retry Unsupported'), 200);
      expect(find.text('Retry Unsupported'), findsOneWidget);

      await tester.scrollUntilVisible(find.textContaining('loan (create)'), 200);
      expect(find.textContaining('loan (create)'), findsOneWidget);

      await tester.runAsync(() => dbManager.close());
    },
  );
}
