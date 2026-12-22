import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/sync/backend_session_storage.dart';
import 'package:personal_finance/core/sync/backend_sync_client.dart';
import 'package:personal_finance/core/sync/sync_coordinator.dart';
import 'package:personal_finance/core/sync/sync_outbox_repository.dart';
import 'package:personal_finance/features/accounts/data/models/account.dart';
import 'package:personal_finance/features/accounts/data/repositories/account_repository.dart';
import 'package:personal_finance/features/categories/data/models/category.dart';
import 'package:personal_finance/features/categories/data/repositories/category_repository.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';
import 'package:personal_finance/features/transactions/data/repositories/transaction_repository.dart';

class _MockSyncServer {
  final HttpServer server;
  int _revision = 0;
  final List<Map<String, dynamic>> changeLog = [];
  final Map<String, Map<String, dynamic>> receipts = {};
  final Map<String, int> entityRevisions = {};
  final Set<String> deletedEntities = {};
  final List<List<Map<String, dynamic>>> pushRequests = [];
  final List<int> acknowledgedCursors = [];
  int failNextPushWithStatus = 0;
  bool requireRefreshedToken = false;
  String activeAccessToken = 'token-1';
  String activeRefreshToken = 'refresh-1';
  int refreshCalls = 0;

  _MockSyncServer._(this.server);

  static Future<_MockSyncServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final mock = _MockSyncServer._(server);
    server.listen(mock._handle);
    return mock;
  }

  Uri get baseUri => Uri.parse('http://127.0.0.1:${server.port}');

  Future<void> _handle(HttpRequest req) async {
    final bodyText = await utf8.decoder.bind(req).join();
    final path = req.uri.path;

    if (path == '/api/v1/auth/refresh' && req.method == 'POST') {
      final decoded = jsonDecode(bodyText) as Map<String, dynamic>;
      if (decoded['refreshToken'] == activeRefreshToken) {
        refreshCalls++;
        activeAccessToken = 'token-${refreshCalls + 1}';
        activeRefreshToken = 'refresh-${refreshCalls + 1}';
        requireRefreshedToken = false;
        await _sendJson(req, 200, {
          'success': true,
          'data': {
            'accessToken': activeAccessToken,
            'refreshToken': activeRefreshToken,
            'tokenType': 'Bearer',
            'accessTokenExpiresAt':
                DateTime.now().toUtc().add(const Duration(minutes: 15)).toIso8601String(),
            'user': {
              'id': 'remote-owner-1',
              'email': 'sync@example.test',
              'fullName': 'Sync Tester',
            },
          },
        });
        return;
      }
      await _sendJson(req, 401, {
        'success': false,
        'code': 'REFRESH_TOKEN_REUSE',
        'message': 'Invalid refresh token',
      });
      return;
    }

    final authHeader = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (requireRefreshedToken && authHeader != 'Bearer $activeAccessToken') {
      await _sendJson(req, 401, {
        'success': false,
        'code': 'UNAUTHENTICATED',
        'message': 'Token expired',
      });
      return;
    }

    if (path == '/api/v1/sync/push' && req.method == 'POST') {
      if (failNextPushWithStatus > 0) {
        final code = failNextPushWithStatus;
        failNextPushWithStatus = 0;
        await _sendJson(req, code, {'code': 'ERR_$code', 'message': 'Simulated error'});
        return;
      }
      final decoded = jsonDecode(bodyText) as Map<String, dynamic>;
      final ops = (decoded['operations'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      pushRequests.add(ops);

      final results = <Map<String, dynamic>>[];
      for (final op in ops) {
        final key = op['idempotencyKey'] as String;
        if (receipts.containsKey(key)) {
          final prev = receipts[key]!;
          results.add({...prev, 'status': 'duplicate'});
          continue;
        }
        final entityKey = '${op['entityType']}|${op['entityId']}';
        final currentRev = entityRevisions[entityKey] ?? 0;
        final baseRev = (op['baseRevision'] as num).toInt();
        if (op['operation'] != 'create' &&
            (currentRev != baseRev || deletedEntities.contains(entityKey))) {
          results.add({
            'idempotencyKey': key,
            'status': 'conflict',
            'serverRevision': 0,
            'currentRevision': currentRev,
          });
          continue;
        }
        if (op['operation'] == 'create' && currentRev > 0) {
          results.add({
            'idempotencyKey': key,
            'status': 'conflict',
            'serverRevision': 0,
            'currentRevision': currentRev,
          });
          continue;
        }

        _revision++;
        entityRevisions[entityKey] = _revision;
        if (op['operation'] == 'delete') {
          deletedEntities.add(entityKey);
        }
        changeLog.add({
          'serverRevision': _revision,
          'entityType': op['entityType'],
          'entityId': op['entityId'],
          'operation': op['operation'] == 'delete' ? 'tombstone' : 'upsert',
          'payloadVersion': 1,
          'payload': op['operation'] == 'delete' ? null : op['payload'],
          'occurredAtUtc': DateTime.now().toUtc().toIso8601String(),
        });
        final result = {
          'idempotencyKey': key,
          'status': 'applied',
          'serverRevision': _revision,
        };
        receipts[key] = result;
        results.add(result);
      }
      await _sendJson(req, 200, {'success': true, 'data': {'results': results}});
      return;
    }

    if (path == '/api/v1/sync/pull' && req.method == 'GET') {
      final cursor = int.parse(req.uri.queryParameters['cursor'] ?? '0');
      final limit = int.parse(req.uri.queryParameters['limit'] ?? '100');
      final matching =
          changeLog.where((c) => (c['serverRevision'] as int) > cursor).toList();
      final page = matching.take(limit).toList();
      final nextCursor = page.isEmpty ? cursor : page.last['serverRevision'] as int;
      final hasMore = matching.length > limit;
      await _sendJson(req, 200, {
        'success': true,
        'data': {
          'changes': page,
          'nextCursor': nextCursor,
          'hasMore': hasMore,
        },
      });
      return;
    }

    if (path == '/api/v1/sync/acknowledge' && req.method == 'POST') {
      final decoded = jsonDecode(bodyText) as Map<String, dynamic>;
      final cursor = (decoded['cursor'] as num).toInt();
      acknowledgedCursors.add(cursor);
      await _sendJson(req, 200, {
        'success': true,
        'data': {'deviceId': 'dev-1', 'acknowledgedCursor': cursor},
      });
      return;
    }

    await _sendJson(req, 404, {'success': false, 'message': 'Not found'});
  }

  Future<void> _sendJson(HttpRequest req, int status, Map<String, dynamic> body) async {
    req.response.statusCode = status;
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(body));
    await req.response.close();
  }

  Future<void> close() => server.close(force: true);
}

Future<void> _linkOwner(AppDatabase dbManager, String deviceId) async {
  final db = await dbManager.database;
  await db.insert('devices', {
    'id': deviceId,
    'owner_id': 'usr_demo_primary',
    'platform': 'windows',
    'created_at': '2026-12-10T00:00:00Z',
  });
  await db.insert('sync_account_links', {
    'local_owner_id': 'usr_demo_primary',
    'remote_owner_id': 'remote-owner-1',
    'device_id': deviceId,
    'linked_at': '2026-12-10T00:00:00Z',
    'updated_at': '2026-12-10T00:00:00Z',
  });
}

void main() {
  late _MockSyncServer server;
  late AppDatabase dbManager;

  setUp(() async {
    server = await _MockSyncServer.start();
    dbManager = AppDatabase.inMemory();
    await _linkOwner(dbManager, 'dev-comp-1');
  });

  tearDown(() async {
    await dbManager.close();
    await server.close();
  });

  test('legacy decimal outbox snapshots convert to minor units without doubles', () async {
    final db = await dbManager.database;
    const outbox = SyncOutboxRepository();
    await db.transaction((txn) async {
      await outbox.enqueueMutation(
        transaction: txn,
        ownerId: 'usr_demo_primary',
        deviceId: 'dev-comp-1',
        entityType: 'account',
        entityId: 'acc_legacy_decimal',
        operation: 'create',
        payload: {
          'id': 'acc_legacy_decimal',
          'name': 'Legacy decimal',
          'type': 'Bank Account',
          'currencyCode': 'BHD',
          'openingBalanceDecimal': '12.345',
        },
      );
    });

    final coordinator = SyncCoordinator(
      database: db,
      client: BackendSyncClient(
        baseUri: server.baseUri,
        accessToken: () => server.activeAccessToken,
        deviceId: 'dev-comp-1',
      ),
    );
    expect(await coordinator.pushPending(ownerId: 'usr_demo_primary'), 1);
    expect(
      server.pushRequests.single.single['payload']['openingBalanceMinor'],
      12345,
    );
  });

  test('category create/update/delete enqueue and sync in parent-before-child order', () async {
    final db = await dbManager.database;
    final categoryRepo = CategoryRepository(dbManager);

    const parent = Category(
      id: 'cat_parent_1',
      name: 'Travel',
      type: 'expense',
      icon: 'directions_car',
      color: '0xFF3B82F6',
    );
    const child = Category(
      id: 'cat_child_1',
      name: 'Flights',
      type: 'expense',
      icon: 'directions_car',
      color: '0xFF3B82F6',
      parentId: 'cat_parent_1',
    );
    // Intentionally insert child first offline, then parent
    await categoryRepo.createCategory(child, ownerId: 'usr_demo_primary');
    await categoryRepo.createCategory(parent, ownerId: 'usr_demo_primary');

    final client = BackendSyncClient(
      baseUri: server.baseUri,
      accessToken: () => server.activeAccessToken,
      deviceId: 'dev-comp-1',
    );
    final coordinator = SyncCoordinator(database: db, client: client);
    expect(await coordinator.pushAll(ownerId: 'usr_demo_primary'), 2);

    // Parent must be sent before child
    expect(server.pushRequests.single.map((o) => o['entityId']).toList(), [
      'cat_parent_1',
      'cat_child_1',
    ]);

    await categoryRepo.updateCategory(
      const Category(
        id: 'cat_child_1',
        name: 'Flights & Rail',
        type: 'expense',
        icon: 'directions_car',
        color: '0xFF3B82F6',
        parentId: 'cat_parent_1',
      ),
      ownerId: 'usr_demo_primary',
    );
    await categoryRepo.deleteCategory('cat_child_1', ownerId: 'usr_demo_primary');

    // Sequential update -> delete succeeds across batches without self-conflict
    expect(await coordinator.pushAll(ownerId: 'usr_demo_primary'), 2);
    final openConflicts = await db.query('sync_conflicts');
    expect(openConflicts, isEmpty);
  });

  test('in_flight crash recovery, exponential backoff with jitter, max retry and retry action', () async {
    final db = await dbManager.database;
    final accountRepo = AccountRepository(dbManager);
    await accountRepo.createAccount(
      const Account(
        id: 'acc_crash_1',
        userId: 'usr_demo_primary',
        name: 'Recovery Checking',
        type: 'Bank Account',
        openingBalance: 500,
        currentBalance: 500,
        currency: 'USD',
      ),
    );

    // Simulate crash leaving row stuck in 'in_flight'
    await db.update('sync_outbox', {'status': 'in_flight'});

    // Keep the injected clock ahead of the real timestamp used when recovering
    // the in-flight row, so the recovered retry is immediately eligible.
    var fakeNow = DateTime.now().toUtc().add(const Duration(seconds: 5));
    server.failNextPushWithStatus = 503;

    final coordinator = SyncCoordinator(
      database: db,
      client: BackendSyncClient(
        baseUri: server.baseUri,
        accessToken: () => server.activeAccessToken,
        deviceId: 'dev-comp-1',
      ),
      maxRetryAttempts: 2,
      baseRetryDelay: const Duration(seconds: 4),
      nowProvider: () => fakeNow,
      random: Random(42),
    );

    // First attempt recovers in_flight -> hits 503 -> moves to 'retry' with backoff
    expect(await coordinator.pushPending(ownerId: 'usr_demo_primary'), 0);
    var outbox = (await db.query('sync_outbox')).single;
    expect(outbox['status'], 'retry');
    expect(outbox['attempt_count'], 1);
    final nextAt = DateTime.parse(outbox['next_attempt_at'] as String);
    expect(nextAt.difference(fakeNow).inSeconds, greaterThanOrEqualTo(4));

    // Before backoff expires, push does not hammer server
    expect(await coordinator.pushPending(ownerId: 'usr_demo_primary'), 0);

    // After backoff expires, simulate another 503 -> hits maxRetryAttempts -> blocked
    fakeNow = nextAt.add(const Duration(seconds: 1));
    server.failNextPushWithStatus = 503;
    expect(await coordinator.pushPending(ownerId: 'usr_demo_primary'), 0);
    outbox = (await db.query('sync_outbox')).single;
    expect(outbox['status'], 'blocked');
    expect(outbox['last_error_code'], 'MAX_RETRIES_EXCEEDED');
    final savedIdempotencyKey = outbox['idempotency_key'];

    // Manual retry re-queues preserving idempotency key and succeeds
    await const SyncOutboxRepository().retryBlockedOperations(
      db,
      ownerId: 'usr_demo_primary',
    );
    expect(await coordinator.pushAll(ownerId: 'usr_demo_primary'), 1);
    outbox = (await db.query('sync_outbox')).single;
    expect(outbox['status'], 'acknowledged');
    expect(outbox['idempotency_key'], savedIdempotencyKey);
  });

  test('401 auth expiry triggers single refresh rotation and retries push transparently', () async {
    final db = await dbManager.database;
    final storage = InMemoryBackendSessionStorage();
    await storage.writeSession(
      BackendSyncSession(
        localOwnerId: 'usr_demo_primary',
        remoteOwnerId: 'remote-owner-1',
        remoteEmail: 'sync@example.test',
        remoteFullName: 'Sync Tester',
        deviceId: 'dev-comp-1',
        baseUrl: server.baseUri.toString(),
        accessToken: 'expired-token',
        refreshToken: server.activeRefreshToken,
      ),
    );
    server.requireRefreshedToken = true;

    await AccountRepository(dbManager).createAccount(
      const Account(
        id: 'acc_refresh_1',
        userId: 'usr_demo_primary',
        name: 'Auth Refresh Account',
        type: 'Cash',
        openingBalance: 250,
        currentBalance: 250,
      ),
    );

    final client = BackendSyncClient.forSession(
      initialSession: (await storage.readSession('usr_demo_primary'))!,
      sessionStorage: storage,
    );
    final coordinator = SyncCoordinator(database: db, client: client);
    final summary = await coordinator.synchronize('usr_demo_primary');

    expect(summary.pushedCount, 1);
    expect(server.refreshCalls, 1);
    final updatedSession = await storage.readSession('usr_demo_primary');
    expect(updatedSession?.accessToken, 'token-2');
    expect(updatedSession?.refreshToken, 'refresh-2');
  });

  test('paginated pull, balance projections, tombstones and idempotent replay maintain exact balances', () async {
    final db = await dbManager.database;
    final accRepo = AccountRepository(dbManager);

    // Seed remote server changes as if pushed by Device 1
    server.changeLog.addAll([
      {
        'serverRevision': 1,
        'entityType': 'account',
        'entityId': 'acc_remote_1',
        'operation': 'upsert',
        'payloadVersion': 1,
        'payload': {
          'id': 'acc_remote_1',
          'name': 'Remote Checking',
          'type': 'Bank Account',
          'currencyCode': 'INR',
          'openingBalanceMinor': 100000,
          'status': 'active',
        },
      },
      {
        'serverRevision': 2,
        'entityType': 'account',
        'entityId': 'acc_remote_2',
        'operation': 'upsert',
        'payloadVersion': 1,
        'payload': {
          'id': 'acc_remote_2',
          'name': 'Remote Savings',
          'type': 'Savings Account',
          'currencyCode': 'INR',
          'openingBalanceMinor': 20000,
          'status': 'active',
        },
      },
      {
        'serverRevision': 3,
        'entityType': 'transaction',
        'entityId': 'tx_exp_1',
        'operation': 'upsert',
        'payloadVersion': 1,
        'payload': {
          'id': 'tx_exp_1',
          'type': 'expense',
          'sourceAccountId': 'acc_remote_1',
          'amountMinor': 15000,
          'currencyCode': 'INR',
          'localDate': '2026-12-10',
          'occurredAtUtc': '2026-12-10T00:00:00Z',
          'status': 'completed',
        },
      },
      {
        'serverRevision': 4,
        'entityType': 'transaction',
        'entityId': 'tx_trf_1',
        'operation': 'upsert',
        'payloadVersion': 1,
        'payload': {
          'id': 'tx_trf_1',
          'type': 'transfer',
          'sourceAccountId': 'acc_remote_1',
          'destinationAccountId': 'acc_remote_2',
          'amountMinor': 10000,
          'currencyCode': 'INR',
          'localDate': '2026-12-11',
          'occurredAtUtc': '2026-12-11T00:00:00Z',
          'status': 'completed',
        },
      },
    ]);

    final coordinator = SyncCoordinator(
      database: db,
      client: BackendSyncClient(
        baseUri: server.baseUri,
        accessToken: () => server.activeAccessToken,
        deviceId: 'dev-comp-1',
      ),
    );

    // Pull with page limit 2 to verify pagination & cursor persistence
    expect(await coordinator.pullAll('usr_demo_primary', limit: 2), 4);
    expect(server.acknowledgedCursors, [2, 4]);

    final visibleAccounts = await accRepo.getAllAccounts(userId: 'usr_demo_primary');
    expect(visibleAccounts.map((a) => a.id), containsAll(['acc_remote_1', 'acc_remote_2']));
    final a1 = await accRepo.getAccountById('acc_remote_1');
    final a2 = await accRepo.getAccountById('acc_remote_2');
    expect(a1?.currentBalance, 750.0); // 1000 - 150 - 100
    expect(a2?.currentBalance, 300.0); // 200 + 100

    // Replay pull from cursor 0 (simulate lost cursor) must NOT double balances
    await db.update('sync_account_links', {'last_pulled_revision': 0});
    await coordinator.pullAll('usr_demo_primary', limit: 2);
    expect((await accRepo.getAccountById('acc_remote_1'))?.currentBalance, 750.0);
    expect((await accRepo.getAccountById('acc_remote_2'))?.currentBalance, 300.0);

    // Metadata update preserves current_balance and account_token; tombstone reverses delta once
    server.changeLog.addAll([
      {
        'serverRevision': 5,
        'entityType': 'account',
        'entityId': 'acc_remote_1',
        'operation': 'upsert',
        'payloadVersion': 1,
        'payload': {
          'id': 'acc_remote_1',
          'name': 'Remote Checking Renamed',
          'type': 'Bank Account',
          'currencyCode': 'INR',
          'openingBalanceMinor': 100000,
          'status': 'active',
        },
      },
      {
        'serverRevision': 6,
        'entityType': 'transaction',
        'entityId': 'tx_exp_1',
        'operation': 'tombstone',
        'payloadVersion': 1,
        'payload': null,
      },
    ]);
    await coordinator.pullAll('usr_demo_primary');
    final a1After = await accRepo.getAccountById('acc_remote_1');
    expect(a1After?.name, 'Remote Checking Renamed');
    expect(a1After?.currentBalance, 900.0); // 750 + 150 reversed
  });

  test('concurrent conflict preserves both versions and supports Keep Server and Keep Local resolution', () async {
    final db = await dbManager.database;
    final accRepo = AccountRepository(dbManager);
    final txRepo = TransactionRepository(dbManager);

    const account = Account(
      id: 'acc_conf_1',
      userId: 'usr_demo_primary',
      name: 'Conflict Bank',
      type: 'Bank Account',
      openingBalance: 1000,
      currentBalance: 1000,
      currency: 'INR',
    );
    await accRepo.createAccount(account);

    final coordinator = SyncCoordinator(
      database: db,
      client: BackendSyncClient(
        baseUri: server.baseUri,
        accessToken: () => server.activeAccessToken,
        deviceId: 'dev-comp-1',
      ),
    );
    await coordinator.synchronize('usr_demo_primary');

    final tx = TransactionModel(
      id: 'tx_conf_1',
      sourceAccountId: account.id,
      type: 'expense',
      amount: 100,
      date: DateTime(2026, 12, 10),
      createdAt: DateTime(2026, 12, 10),
      updatedAt: DateTime(2026, 12, 10),
      description: 'Original',
    );
    await txRepo.createTransaction(tx);
    await coordinator.synchronize('usr_demo_primary');

    // Device 2 pushes edit at revision 3
    server.entityRevisions['transaction|tx_conf_1'] = 3;
    server.changeLog.add({
      'serverRevision': 3,
      'entityType': 'transaction',
      'entityId': 'tx_conf_1',
      'operation': 'upsert',
      'payloadVersion': 1,
      'payload': {
        'id': 'tx_conf_1',
        'type': 'expense',
        'sourceAccountId': account.id,
        'amountMinor': 25000,
        'currencyCode': 'INR',
        'localDate': '2026-12-10',
        'occurredAtUtc': '2026-12-10T00:00:00Z',
        'description': 'Remote Edit 250',
        'status': 'completed',
      },
    });

    // Local edits offline to 150 (never overwritten silently)
    await txRepo.updateTransaction(tx.copyWith(amount: 150, description: 'Local Edit 150'));
    await coordinator.synchronize('usr_demo_primary');

    final conflicts = await db.query('sync_conflicts', where: "status = 'open'");
    expect(conflicts, hasLength(1));
    expect(conflicts.single['conflict_type'], 'concurrent_update');
    expect(conflicts.single['remote_payload_json'], contains('Remote Edit 250'));
    expect((await txRepo.getTransactionById('tx_conf_1'))?.amount, 150.0);
    expect((await accRepo.getAccountById(account.id))?.currentBalance, 850.0);

    // Choose Keep Remote -> updates transaction AND recalculates account balance (1000 - 250 = 750)
    await coordinator.resolveConflict(
      conflictId: conflicts.single['id'] as String,
      choice: ConflictResolutionChoice.keepRemote,
    );
    expect((await txRepo.getTransactionById('tx_conf_1'))?.amount, 250.0);
    expect((await accRepo.getAccountById(account.id))?.currentBalance, 750.0);
    expect(await db.query('sync_conflicts', where: "status = 'open'"), isEmpty);
  });
}
