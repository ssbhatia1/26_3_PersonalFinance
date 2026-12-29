import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/sync/backend_sync_client.dart';
import 'package:personal_finance/core/sync/sync_coordinator.dart';
import 'package:personal_finance/core/sync/sync_outbox_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase databaseManager;

  setUp(() async {
    databaseManager = AppDatabase.inMemory();
    final db = await databaseManager.database;
    await db.insert('devices', {
      'id': 'device_sync_coordinator_test',
      'owner_id': 'usr_demo_primary',
      'platform': 'windows',
      'created_at': '2026-12-10T00:00:00Z',
    });
  });

  tearDown(() async => databaseManager.close());

  test('unsupported queued record types are isolated and reported as blocked', () async {
    final db = await databaseManager.database;
    final outbox = const SyncOutboxRepository();
    await db.transaction((txn) async {
      await outbox.enqueueMutation(
        transaction: txn,
        ownerId: 'usr_demo_primary',
        deviceId: 'device_sync_coordinator_test',
        entityType: 'attachment',
        entityId: 'attachment_pending_sync_test',
        operation: 'create',
        payload: {'id': 'attachment_pending_sync_test'},
      );
    });
    final coordinator = SyncCoordinator(
      database: db,
      client: BackendSyncClient(
        baseUri: Uri.parse('http://127.0.0.1:1'),
        accessToken: () => 'test-token',
        deviceId: 'device_sync_coordinator_test',
      ),
    );

    expect(await coordinator.pushPending(), 0);

    final mutation = (await db.query('sync_outbox')).single;
    expect(mutation['status'], 'blocked');
    expect(mutation['last_error_code'], 'UNSUPPORTED_ENTITY');
  });
}
