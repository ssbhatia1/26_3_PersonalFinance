import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/sync/sync_outbox_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase databaseManager;
  late SyncOutboxRepository repository;

  setUp(() async {
    databaseManager = AppDatabase.inMemory();
    repository = const SyncOutboxRepository();
    final db = await databaseManager.database;
    await db.insert('devices', {
      'id': 'device_sync_test',
      'owner_id': 'usr_demo_primary',
      'platform': 'windows',
      'created_at': '2026-12-10T00:00:00Z',
    });
  });

  tearDown(() async {
    await databaseManager.close();
  });

  test('queues mutation and advances local revision atomically', () async {
    final db = await databaseManager.database;
    late String mutationId;

    await db.transaction((transaction) async {
      mutationId = await repository.enqueueMutation(
        transaction: transaction,
        ownerId: 'usr_demo_primary',
        deviceId: 'device_sync_test',
        entityType: 'account',
        entityId: 'account_sync_test',
        operation: 'create',
        payload: {'id': 'account_sync_test', 'currencyCode': 'INR'},
      );
    });

    final outbox = await db.query('sync_outbox');
    expect(outbox, hasLength(1));
    expect(outbox.single['id'], mutationId);
    expect(outbox.single['idempotency_key'], mutationId);
    expect(outbox.single['base_revision'], 0);
    expect(outbox.single['payload_json'], contains('"currencyCode":"INR"'));

    final state = await db.query('sync_state');
    expect(state.single['local_revision'], 1);
    expect(state.single['server_revision'], 0);
    expect(state.single['last_mutation_id'], mutationId);
  });

  test('later queued mutations expect successive server revisions', () async {
    final db = await databaseManager.database;

    await db.transaction((transaction) async {
      await repository.enqueueMutation(
        transaction: transaction,
        ownerId: 'usr_demo_primary',
        deviceId: 'device_sync_test',
        entityType: 'account',
        entityId: 'account_sync_test',
        operation: 'create',
        payload: {'id': 'account_sync_test'},
      );
      await repository.enqueueMutation(
        transaction: transaction,
        ownerId: 'usr_demo_primary',
        deviceId: 'device_sync_test',
        entityType: 'account',
        entityId: 'account_sync_test',
        operation: 'update',
        payload: {'id': 'account_sync_test', 'name': 'Updated'},
      );
    });

    final rows = await db.query(
      'sync_outbox',
      columns: ['base_revision'],
      orderBy: 'created_at, id',
    );
    expect(rows.map((row) => row['base_revision']), [0, 1]);
    final state = await db.query('sync_state');
    expect(state.single['local_revision'], 2);
  });

  test(
    'outbox mutation rolls back with its surrounding local transaction',
    () async {
      final db = await databaseManager.database;

      await expectLater(
        db.transaction((transaction) async {
          await repository.enqueueMutation(
            transaction: transaction,
            ownerId: 'usr_demo_primary',
            deviceId: 'device_sync_test',
            entityType: 'account',
            entityId: 'account_sync_test',
            operation: 'create',
            payload: {'id': 'account_sync_test'},
          );
          throw StateError('rollback transaction');
        }),
        throwsA(isA<StateError>()),
      );

      expect(await db.query('sync_outbox'), isEmpty);
      expect(await db.query('sync_state'), isEmpty);
    },
  );
}
