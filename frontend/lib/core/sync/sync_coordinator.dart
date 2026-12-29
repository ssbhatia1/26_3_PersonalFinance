import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../services/crypto_utils.dart';
import '../utils/currency_amount.dart';
import 'backend_sync_client.dart';
import 'sync_outbox_repository.dart';

enum ConflictResolutionChoice { keepLocal, keepRemote }

class SyncRunResult {
  final int pushedCount;
  final int pulledCount;
  final int blockedCount;
  final int conflictCount;
  final int retryCount;
  final bool authRequired;
  final String? errorMessage;
  final DateTime completedAt;

  const SyncRunResult({
    this.pushedCount = 0,
    this.pulledCount = 0,
    this.blockedCount = 0,
    this.conflictCount = 0,
    this.retryCount = 0,
    this.authRequired = false,
    this.errorMessage,
    required this.completedAt,
  });
}

/// Coordinates local-first SQLite outbox push and cursor-based pull sync.
class SyncCoordinator {
  static const _serverSupportedTypes = {
    'category',
    'account',
    'transaction',
    'budget',
    'loan',
    'loan_repayment',
    'recurring_transaction',
    'financial_goal',
    'investment',
  };
  static const _uuid = Uuid();

  final Database database;
  final BackendSyncClient client;
  final SyncOutboxRepository outboxRepository;
  final int maxRetryAttempts;
  final Duration baseRetryDelay;
  final DateTime Function() _nowProvider;
  final Random _random;

  bool _isRunning = false;

  SyncCoordinator({
    required this.database,
    required this.client,
    this.outboxRepository = const SyncOutboxRepository(),
    this.maxRetryAttempts = 5,
    this.baseRetryDelay = const Duration(seconds: 2),
    DateTime Function()? nowProvider,
    Random? random,
  }) : _nowProvider = nowProvider ?? (() => DateTime.now().toUtc()),
       _random = random ?? Random();

  /// Runs a complete push -> pull synchronization cycle with single-flight protection.
  Future<SyncRunResult> synchronize(
    String localOwnerId, {
    int pushBatchSize = 50,
    int pullPageSize = 100,
  }) async {
    if (_isRunning) {
      return SyncRunResult(
        errorMessage: 'Synchronization is already in progress',
        completedAt: _nowProvider(),
      );
    }
    _isRunning = true;
    try {
      await outboxRepository.recoverInFlightMutations(
        database,
        ownerId: localOwnerId,
      );
      final pushed = await pushAll(ownerId: localOwnerId, limit: pushBatchSize);
      final pulled = await pullAll(localOwnerId, limit: pullPageSize);

      final blockedCount =
          Sqflite.firstIntValue(
            await database.rawQuery(
              "SELECT COUNT(*) FROM sync_outbox WHERE owner_id = ? AND status = 'blocked'",
              [localOwnerId],
            ),
          ) ??
          0;
      final retryCount =
          Sqflite.firstIntValue(
            await database.rawQuery(
              "SELECT COUNT(*) FROM sync_outbox WHERE owner_id = ? AND status = 'retry'",
              [localOwnerId],
            ),
          ) ??
          0;
      final conflictCount =
          Sqflite.firstIntValue(
            await database.rawQuery(
              "SELECT COUNT(*) FROM sync_conflicts WHERE owner_id = ? AND status = 'open'",
              [localOwnerId],
            ),
          ) ??
          0;
      final authRows = await database.query(
        'sync_outbox',
        columns: ['id'],
        where: "owner_id = ? AND status = 'blocked' AND last_error_code = ?",
        whereArgs: [localOwnerId, 'AUTH_REQUIRED'],
        limit: 1,
      );
      final now = _nowProvider().toIso8601String();
      await database.update(
        'sync_account_links',
        {
          'last_synced_at': now,
          'last_sync_error': authRows.isNotEmpty
              ? 'Backend session expired. Re-authenticate to continue syncing.'
              : null,
          'updated_at': now,
        },
        where: 'local_owner_id = ?',
        whereArgs: [localOwnerId],
      );

      return SyncRunResult(
        pushedCount: pushed,
        pulledCount: pulled,
        blockedCount: blockedCount,
        conflictCount: conflictCount,
        retryCount: retryCount,
        authRequired: authRows.isNotEmpty,
        completedAt: _nowProvider(),
      );
    } on SyncHttpException catch (error) {
      await _recordLinkError(localOwnerId, error.toString());
      return SyncRunResult(
        authRequired: error.isUnauthorized,
        errorMessage: error.serverMessage ?? error.toString(),
        completedAt: _nowProvider(),
      );
    } on TimeoutException catch (_) {
      await _recordLinkError(localOwnerId, 'Sync request timed out');
      return SyncRunResult(
        errorMessage:
            'Sync request timed out; pending changes remain queued locally.',
        completedAt: _nowProvider(),
      );
    } on IOException catch (_) {
      await _recordLinkError(localOwnerId, 'Network unreachable');
      return SyncRunResult(
        errorMessage: 'Network unreachable; offline mode remains active.',
        completedAt: _nowProvider(),
      );
    } finally {
      _isRunning = false;
    }
  }

  Future<void> _recordLinkError(String localOwnerId, String message) async {
    await database.update(
      'sync_account_links',
      {
        'last_sync_error': message,
        'updated_at': _nowProvider().toIso8601String(),
      },
      where: 'local_owner_id = ?',
      whereArgs: [localOwnerId],
    );
  }

  /// Drains all due outbox batches safely within bounded per-request limits.
  Future<int> pushAll({
    String? ownerId,
    int limit = 50,
    int maxBatches = 50,
  }) async {
    var totalAcknowledged = 0;
    for (var batch = 0; batch < maxBatches; batch++) {
      final acknowledged = await pushPending(limit: limit, ownerId: ownerId);
      if (acknowledged == 0) break;
      totalAcknowledged += acknowledged;
    }
    return totalAcknowledged;
  }

  Future<int> pushPending({int limit = 50, String? ownerId}) async {
    await outboxRepository.recoverInFlightMutations(database, ownerId: ownerId);
    final nowIso = _nowProvider().toIso8601String();
    final boundedLimit = limit.clamp(1, 100);

    final whereParts = <String>[
      "status IN ('pending', 'retry')",
      '(next_attempt_at IS NULL OR next_attempt_at <= ?)',
    ];
    final whereArgs = <Object?>[nowIso];
    if (ownerId != null) {
      whereParts.add('owner_id = ?');
      whereArgs.add(ownerId);
    }

    final rows = await database.query(
      'sync_outbox',
      where: whereParts.join(' AND '),
      whereArgs: whereArgs,
      orderBy: 'created_at ASC, rowid ASC',
    );
    if (rows.isEmpty) return 0;

    final unsupportedRows = rows
        .where((row) => !_serverSupportedTypes.contains(row['entity_type']))
        .toList();
    await _markUnsupported(unsupportedRows);

    final supportedRows = rows
        .where((row) => _serverSupportedTypes.contains(row['entity_type']))
        .toList();
    if (supportedRows.isEmpty) return 0;

    // Pick only the oldest unacknowledged operation per (owner_id, entity_type, entity_id)
    // so sequential create -> update -> delete on one entity never conflict with themselves.
    final headByEntity = <String, Map<String, Object?>>{};
    for (final row in supportedRows) {
      final key =
          '${row['owner_id']}|${row['entity_type']}|${row['entity_id']}';
      headByEntity.putIfAbsent(key, () => row);
    }

    final orderedRows = _orderPushBatch(
      headByEntity.values.toList(),
    ).take(boundedLimit).toList();
    if (orderedRows.isEmpty) return 0;

    final operations = orderedRows.map(_wireOperation).toList();
    await _markInFlight(orderedRows);

    List<Map<String, dynamic>> results;
    try {
      results = await client.push(operations);
    } on SyncHttpException catch (error) {
      await _recordPushFailure(orderedRows, error);
      return 0;
    } on TimeoutException {
      await _recordPushFailure(orderedRows, null);
      return 0;
    } on IOException {
      await _recordPushFailure(orderedRows, null);
      return 0;
    }

    final rowByKey = {
      for (final row in orderedRows) row['idempotency_key'] as String: row,
    };
    var acknowledged = 0;
    final ackNow = _nowProvider().toIso8601String();

    await database.transaction((txn) async {
      for (final result in results) {
        final key = result['idempotencyKey'] as String;
        final status = result['status'] as String?;
        final row = rowByKey[key];

        if (status == 'applied' || status == 'duplicate') {
          await txn.update(
            'sync_outbox',
            {
              'status': 'acknowledged',
              'updated_at': ackNow,
              'last_error_code': null,
            },
            where: 'idempotency_key = ?',
            whereArgs: [key],
          );
          if (row != null) {
            final serverRevision = (result['serverRevision'] as num?)?.toInt();
            if (serverRevision != null && serverRevision > 0) {
              await _updateStateAndChainedBaseRevisions(
                txn: txn,
                ownerId: row['owner_id'] as String,
                entityType: row['entity_type'] as String,
                entityId: row['entity_id'] as String,
                serverRevision: serverRevision,
                nowIso: ackNow,
              );
            }
          }
          acknowledged++;
        } else {
          await txn.update(
            'sync_outbox',
            {
              'status': 'blocked',
              'updated_at': ackNow,
              'last_error_code': status == 'conflict'
                  ? 'CONFLICT'
                  : (result['errorCode'] as String? ?? 'REJECTED'),
            },
            where: 'idempotency_key = ?',
            whereArgs: [key],
          );
          if (status == 'conflict' && row != null) {
            final currentRev =
                (result['currentRevision'] as num?)?.toInt() ?? 0;
            await _recordConflict(
              txn: txn,
              ownerId: row['owner_id'] as String,
              entityType: row['entity_type'] as String,
              entityId: row['entity_id'] as String,
              conflictType: (row['operation'] == 'delete')
                  ? 'delete_vs_update'
                  : 'concurrent_update',
              localOperation: row['operation'] as String,
              remoteOperation: 'upsert',
              localPayloadJson: row['payload_json'] as String,
              remotePayloadJson: null,
              localBaseRevision: (row['base_revision'] as num?)?.toInt() ?? 0,
              serverRevision: currentRev,
              nowIso: ackNow,
            );
          }
        }
      }
    });
    return acknowledged;
  }

  List<Map<String, Object?>> _orderPushBatch(List<Map<String, Object?>> rows) {
    final nonDeleteCategories = rows
        .where(
          (r) => r['entity_type'] == 'category' && r['operation'] != 'delete',
        )
        .toList();
    final deleteCategories = rows
        .where(
          (r) => r['entity_type'] == 'category' && r['operation'] == 'delete',
        )
        .toList();
    final nonDeleteAccounts = rows
        .where(
          (r) => r['entity_type'] == 'account' && r['operation'] != 'delete',
        )
        .toList();
    final deleteAccounts = rows
        .where(
          (r) => r['entity_type'] == 'account' && r['operation'] == 'delete',
        )
        .toList();
    final transactions = rows
        .where((r) => r['entity_type'] == 'transaction')
        .toList();
    final budgets = rows.where((r) => r['entity_type'] == 'budget').toList();
    final loans = rows.where((r) => r['entity_type'] == 'loan').toList();
    final repayments = rows
        .where((r) => r['entity_type'] == 'loan_repayment')
        .toList();
    final recurring = rows
        .where((r) => r['entity_type'] == 'recurring_transaction')
        .toList();
    final goals = rows
        .where((r) => r['entity_type'] == 'financial_goal')
        .toList();
    final investments = rows
        .where((r) => r['entity_type'] == 'investment')
        .toList();

    return [
      ..._topologicalCategories(nonDeleteCategories),
      ...nonDeleteAccounts,
      ...transactions,
      ...budgets,
      ...recurring,
      ...loans,
      ...goals,
      ...investments,
      ...repayments,
      ...deleteAccounts,
      ...deleteCategories.reversed,
    ];
  }

  List<Map<String, Object?>> _topologicalCategories(
    List<Map<String, Object?>> categories,
  ) {
    if (categories.length <= 1) return categories;
    final byId = {for (final c in categories) c['entity_id'] as String: c};
    final visited = <String>{};
    final result = <Map<String, Object?>>[];

    void visit(String id, Set<String> visiting) {
      if (visited.contains(id) || visiting.contains(id)) return;
      final row = byId[id];
      if (row == null) return;
      visiting.add(id);
      final payload =
          jsonDecode(row['payload_json'] as String) as Map<String, dynamic>;
      final parentId = payload['parentId'] as String?;
      if (parentId != null && byId.containsKey(parentId)) {
        visit(parentId, visiting);
      }
      visiting.remove(id);
      visited.add(id);
      result.add(row);
    }

    for (final c in categories) {
      visit(c['entity_id'] as String, <String>{});
    }
    return result;
  }

  Future<void> _markInFlight(List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) return;
    final now = _nowProvider().toIso8601String();
    await database.transaction((txn) async {
      for (final row in rows) {
        await txn.update(
          'sync_outbox',
          {'status': 'in_flight', 'updated_at': now},
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
    });
  }

  Future<void> _updateStateAndChainedBaseRevisions({
    required Transaction txn,
    required String ownerId,
    required String entityType,
    required String entityId,
    required int serverRevision,
    required String nowIso,
  }) async {
    final existingState = await txn.query(
      'sync_state',
      columns: ['server_revision', 'local_revision'],
      where: 'owner_id = ? AND entity_type = ? AND entity_id = ?',
      whereArgs: [ownerId, entityType, entityId],
      limit: 1,
    );
    if (existingState.isEmpty) {
      await txn.insert('sync_state', {
        'owner_id': ownerId,
        'entity_type': entityType,
        'entity_id': entityId,
        'local_revision': 1,
        'server_revision': serverRevision,
        'last_synced_at': nowIso,
      });
    } else {
      final prev =
          (existingState.single['server_revision'] as num?)?.toInt() ?? 0;
      await txn.update(
        'sync_state',
        {
          'server_revision': serverRevision > prev ? serverRevision : prev,
          'last_synced_at': nowIso,
        },
        where: 'owner_id = ? AND entity_type = ? AND entity_id = ?',
        whereArgs: [ownerId, entityType, entityId],
      );
    }

    // Rebase remaining unacknowledged mutations for the same entity onto serverRevision.
    final remaining = await txn.query(
      'sync_outbox',
      columns: ['id'],
      where:
          "owner_id = ? AND entity_type = ? AND entity_id = ? AND status != 'acknowledged'",
      whereArgs: [ownerId, entityType, entityId],
      orderBy: 'created_at ASC, rowid ASC',
    );
    for (var i = 0; i < remaining.length; i++) {
      await txn.update(
        'sync_outbox',
        {'base_revision': serverRevision + i, 'updated_at': nowIso},
        where: 'id = ?',
        whereArgs: [remaining[i]['id']],
      );
    }
  }

  Future<void> _markUnsupported(List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) return;
    final now = _nowProvider().toIso8601String();
    await database.transaction((txn) async {
      for (final row in rows) {
        await txn.update(
          'sync_outbox',
          {
            'status': 'blocked',
            'last_error_code': 'UNSUPPORTED_ENTITY',
            'updated_at': now,
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
    });
  }

  Map<String, dynamic> _wireOperation(Map<String, Object?> row) {
    final payload = Map<String, dynamic>.from(
      jsonDecode(row['payload_json'] as String) as Map,
    );
    final type = row['entity_type'] as String;
    if (type == 'account' && row['operation'] != 'delete') {
      final currency = (payload['currencyCode'] as String?) ?? 'INR';
      if (payload['openingBalanceMinor'] == null &&
          payload['openingBalanceDecimal'] != null) {
        payload['openingBalanceMinor'] = CurrencyAmount.parseMinorUnits(
          payload['openingBalanceDecimal'].toString(),
          currency,
        );
      }
      if (payload['creditLimitMinor'] == null &&
          payload['creditLimitDecimal'] != null) {
        payload['creditLimitMinor'] = CurrencyAmount.parseMinorUnits(
          payload['creditLimitDecimal'].toString(),
          currency,
        );
      }
      if (payload['status'] == 'inactive') {
        payload['status'] = 'closed';
      }
    }
    if (type == 'transaction' && row['operation'] != 'delete') {
      payload['amountMinor'] ??= CurrencyAmount.parseMinorUnits(
        payload['amountDecimal'].toString(),
        payload['currencyCode'] as String,
      );
      payload['occurredAtUtc'] ??= '${payload['localDate']}T00:00:00Z';
      payload['timezoneId'] ??= 'UTC';
    }
    return {
      'idempotencyKey': row['idempotency_key'],
      'entityType': type,
      'entityId': row['entity_id'],
      'operation': row['operation'],
      'baseRevision': row['base_revision'] ?? 0,
      'payloadVersion': row['payload_version'],
      'payload': payload,
    };
  }

  Future<void> _recordPushFailure(
    List<Map<String, Object?>> rows,
    SyncHttpException? error,
  ) async {
    final now = _nowProvider();
    final retryable = error == null || error.isRetryable;
    await database.transaction((txn) async {
      for (final row in rows) {
        final attempts = ((row['attempt_count'] as num?)?.toInt() ?? 0) + 1;
        final isAuth = error?.isUnauthorized == true;
        final maxReached = attempts >= maxRetryAttempts;
        final permanent = isAuth || !retryable || maxReached;
        final errorCode = isAuth
            ? 'AUTH_REQUIRED'
            : (maxReached && retryable)
            ? 'MAX_RETRIES_EXCEEDED'
            : (error?.statusCode.toString() ?? 'NETWORK_ERROR');

        DateTime? nextAttempt;
        if (!permanent) {
          final baseMs =
              baseRetryDelay.inMilliseconds * (1 << (attempts - 1).clamp(0, 5));
          final jitterBound = (baseMs * 0.25).round();
          final jitterMs = jitterBound > 0
              ? _random.nextInt(jitterBound + 1)
              : 0;
          nextAttempt = now.add(Duration(milliseconds: baseMs + jitterMs));
        }

        await txn.update(
          'sync_outbox',
          {
            'status': permanent ? 'blocked' : 'retry',
            'attempt_count': attempts,
            'next_attempt_at': nextAttempt?.toIso8601String(),
            'last_error_code': errorCode,
            'updated_at': now.toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
    });
  }

  /// Paginates through all available remote changes safely, advancing cursor page by page.
  Future<int> pullAll(
    String localOwnerId, {
    int limit = 100,
    int maxPages = 50,
  }) async {
    var totalPulled = 0;
    for (var page = 0; page < maxPages; page++) {
      final result = await _pullSinglePage(localOwnerId, limit: limit);
      totalPulled += result.appliedOrCheckedCount;
      if (!result.hasMore) break;
    }
    return totalPulled;
  }

  Future<int> pullAndApply(String localOwnerId, {int limit = 100}) async {
    final result = await _pullSinglePage(localOwnerId, limit: limit);
    return result.appliedOrCheckedCount;
  }

  Future<_PullPageResult> _pullSinglePage(
    String localOwnerId, {
    int limit = 100,
  }) async {
    final links = await database.query(
      'sync_account_links',
      where: 'local_owner_id = ?',
      whereArgs: [localOwnerId],
      limit: 1,
    );
    if (links.isEmpty) {
      return const _PullPageResult(0, false);
    }
    final cursor = (links.first['last_pulled_revision'] as int?) ?? 0;
    final boundedLimit = limit.clamp(1, 200);
    final page = await client.pull(cursor: cursor, limit: boundedLimit);
    final changes = (page['changes'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final nextCursor = (page['nextCursor'] as num?)?.toInt() ?? cursor;
    final hasMore = (page['hasMore'] as bool?) ?? false;

    if (changes.isEmpty && nextCursor <= cursor) {
      return _PullPageResult(0, hasMore);
    }

    final nowIso = _nowProvider().toIso8601String();
    await database.transaction((txn) async {
      for (final change in changes) {
        final revision = (change['serverRevision'] as num).toInt();
        final entityType = change['entityType'] as String;
        final entityId = change['entityId'] as String;
        final remoteOperation = change['operation'] as String;
        final payload = change['payload'] == null
            ? null
            : Map<String, dynamic>.from(change['payload'] as Map);

        final existingState = await txn.query(
          'sync_state',
          columns: ['server_revision'],
          where: 'owner_id = ? AND entity_type = ? AND entity_id = ?',
          whereArgs: [localOwnerId, entityType, entityId],
          limit: 1,
        );
        final localServerRev = existingState.isEmpty
            ? 0
            : ((existingState.single['server_revision'] as num?)?.toInt() ?? 0);

        // Idempotent replay / own-push echo protection:
        // If local already holds this revision (and no open conflict awaits remote payload),
        // only fill missing remote conflict payload if an open conflict exists.
        if (revision <= localServerRev) {
          await _backfillOpenConflictRemotePayload(
            txn: txn,
            ownerId: localOwnerId,
            entityType: entityType,
            entityId: entityId,
            remoteOperation: remoteOperation,
            remotePayload: payload,
            serverRevision: revision,
          );
          continue;
        }

        // Conflict protection: if local has unacknowledged pending/retry/blocked mutations,
        // NEVER overwrite local financial data silently. Record conflict for explicit resolution.
        final pendingLocal = await txn.query(
          'sync_outbox',
          where:
              "owner_id = ? AND entity_type = ? AND entity_id = ? AND status != 'acknowledged'",
          whereArgs: [localOwnerId, entityType, entityId],
          orderBy: 'created_at ASC, rowid ASC',
        );
        if (pendingLocal.isNotEmpty) {
          final latestLocal = pendingLocal.last;
          final localOp = latestLocal['operation'] as String;
          final conflictType =
              (remoteOperation == 'tombstone' && localOp != 'delete')
              ? 'update_vs_delete'
              : (localOp == 'delete' && remoteOperation != 'tombstone')
              ? 'delete_vs_update'
              : 'concurrent_update';
          await _recordConflict(
            txn: txn,
            ownerId: localOwnerId,
            entityType: entityType,
            entityId: entityId,
            conflictType: conflictType,
            localOperation: localOp,
            remoteOperation: remoteOperation,
            localPayloadJson: latestLocal['payload_json'] as String,
            remotePayloadJson: payload == null ? null : jsonEncode(payload),
            localBaseRevision:
                (latestLocal['base_revision'] as num?)?.toInt() ?? 0,
            serverRevision: revision,
            nowIso: nowIso,
          );
          for (final p in pendingLocal) {
            await txn.update(
              'sync_outbox',
              {
                'status': 'blocked',
                'last_error_code': 'CONFLICT',
                'updated_at': nowIso,
              },
              where: 'id = ?',
              whereArgs: [p['id']],
            );
          }
          await _upsertSyncState(
            txn: txn,
            ownerId: localOwnerId,
            entityType: entityType,
            entityId: entityId,
            serverRevision: revision,
            nowIso: nowIso,
          );
          continue;
        }

        final hierarchyOk = await _applyChange(
          txn,
          localOwnerId,
          change,
          payload,
        );
        if (!hierarchyOk) {
          await _recordConflict(
            txn: txn,
            ownerId: localOwnerId,
            entityType: entityType,
            entityId: entityId,
            conflictType: 'hierarchy_conflict',
            localOperation: 'update',
            remoteOperation: remoteOperation,
            localPayloadJson: jsonEncode({'id': entityId}),
            remotePayloadJson: payload == null ? null : jsonEncode(payload),
            localBaseRevision: localServerRev,
            serverRevision: revision,
            nowIso: nowIso,
          );
        }
        await _upsertSyncState(
          txn: txn,
          ownerId: localOwnerId,
          entityType: entityType,
          entityId: entityId,
          serverRevision: revision,
          nowIso: nowIso,
        );
      }

      if (nextCursor > cursor) {
        await txn.update(
          'sync_account_links',
          {'last_pulled_revision': nextCursor, 'updated_at': nowIso},
          where: 'local_owner_id = ?',
          whereArgs: [localOwnerId],
        );
      }
    });

    if (nextCursor > cursor) {
      try {
        await client.acknowledge(nextCursor);
      } catch (_) {
        // Local cursor is already committed atomically; server acknowledge can retry next sync.
      }
    }
    return _PullPageResult(changes.length, hasMore);
  }

  Future<void> _upsertSyncState({
    required Transaction txn,
    required String ownerId,
    required String entityType,
    required String entityId,
    required int serverRevision,
    required String nowIso,
  }) async {
    final existing = await txn.query(
      'sync_state',
      columns: ['local_revision'],
      where: 'owner_id = ? AND entity_type = ? AND entity_id = ?',
      whereArgs: [ownerId, entityType, entityId],
      limit: 1,
    );
    if (existing.isEmpty) {
      await txn.insert('sync_state', {
        'owner_id': ownerId,
        'entity_type': entityType,
        'entity_id': entityId,
        'local_revision': 1,
        'server_revision': serverRevision,
        'last_synced_at': nowIso,
      });
    } else {
      await txn.update(
        'sync_state',
        {'server_revision': serverRevision, 'last_synced_at': nowIso},
        where: 'owner_id = ? AND entity_type = ? AND entity_id = ?',
        whereArgs: [ownerId, entityType, entityId],
      );
    }
  }

  Future<void> _recordConflict({
    required Transaction txn,
    required String ownerId,
    required String entityType,
    required String entityId,
    required String conflictType,
    required String localOperation,
    required String remoteOperation,
    required String localPayloadJson,
    required String? remotePayloadJson,
    required int localBaseRevision,
    required int serverRevision,
    required String nowIso,
  }) async {
    final existing = await txn.query(
      'sync_conflicts',
      columns: ['id'],
      where:
          "owner_id = ? AND entity_type = ? AND entity_id = ? AND status = 'open'",
      whereArgs: [ownerId, entityType, entityId],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      await txn.update(
        'sync_conflicts',
        {
          'conflict_type': conflictType,
          'local_operation': localOperation,
          'remote_operation': remoteOperation,
          'local_payload_json': localPayloadJson,
          'remote_payload_json': ?remotePayloadJson,
          'local_base_revision': localBaseRevision,
          'server_revision': serverRevision,
        },
        where: 'id = ?',
        whereArgs: [existing.single['id']],
      );
      return;
    }

    await txn.insert('sync_conflicts', {
      'id': _uuid.v4(),
      'owner_id': ownerId,
      'entity_type': entityType,
      'entity_id': entityId,
      'conflict_type': conflictType,
      'local_operation': localOperation,
      'remote_operation': remoteOperation,
      'local_payload_json': localPayloadJson,
      'remote_payload_json': remotePayloadJson,
      'local_base_revision': localBaseRevision,
      'server_revision': serverRevision,
      'status': 'open',
      'created_at': nowIso,
    });
  }

  Future<void> _backfillOpenConflictRemotePayload({
    required Transaction txn,
    required String ownerId,
    required String entityType,
    required String entityId,
    required String remoteOperation,
    required Map<String, dynamic>? remotePayload,
    required int serverRevision,
  }) async {
    final existing = await txn.query(
      'sync_conflicts',
      columns: ['id', 'remote_payload_json', 'server_revision'],
      where:
          "owner_id = ? AND entity_type = ? AND entity_id = ? AND status = 'open'",
      whereArgs: [ownerId, entityType, entityId],
      limit: 1,
    );
    if (existing.isEmpty) return;
    final row = existing.single;
    final currentRev = (row['server_revision'] as num?)?.toInt() ?? 0;
    if (serverRevision >= currentRev &&
        (row['remote_payload_json'] == null ||
            remoteOperation == 'tombstone' ||
            serverRevision > currentRev)) {
      await txn.update(
        'sync_conflicts',
        {
          'remote_operation': remoteOperation,
          'remote_payload_json': remotePayload == null
              ? null
              : jsonEncode(remotePayload),
          'server_revision': serverRevision,
          if (remoteOperation == 'tombstone')
            'conflict_type': 'update_vs_delete',
        },
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
  }

  /// Resolves an open sync conflict atomically in SQLite without losing local integrity.
  Future<void> resolveConflict({
    required String conflictId,
    required ConflictResolutionChoice choice,
  }) async {
    final nowIso = _nowProvider().toIso8601String();
    await database.transaction((txn) async {
      final rows = await txn.query(
        'sync_conflicts',
        where: 'id = ? AND status = ?',
        whereArgs: [conflictId, 'open'],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final conflict = rows.single;
      final ownerId = conflict['owner_id'] as String;
      final entityType = conflict['entity_type'] as String;
      final entityId = conflict['entity_id'] as String;
      final serverRev = (conflict['server_revision'] as num).toInt();

      if (choice == ConflictResolutionChoice.keepRemote) {
        final remoteOperation = conflict['remote_operation'] as String;
        final remotePayloadRaw = conflict['remote_payload_json'] as String?;
        final remotePayload = remotePayloadRaw == null
            ? null
            : Map<String, dynamic>.from(jsonDecode(remotePayloadRaw) as Map);
        await _applyChange(txn, ownerId, {
          'entityType': entityType,
          'entityId': entityId,
          'operation': remoteOperation,
          'serverRevision': serverRev,
        }, remotePayload);
        await txn.update(
          'sync_outbox',
          {
            'status': 'acknowledged',
            'last_error_code': null,
            'updated_at': nowIso,
          },
          where:
              "owner_id = ? AND entity_type = ? AND entity_id = ? AND status != 'acknowledged'",
          whereArgs: [ownerId, entityType, entityId],
        );
        await _upsertSyncState(
          txn: txn,
          ownerId: ownerId,
          entityType: entityType,
          entityId: entityId,
          serverRevision: serverRev,
          nowIso: nowIso,
        );
        await txn.update(
          'sync_conflicts',
          {
            'status': 'resolved_keep_remote',
            'resolution_note': 'Accepted server revision $serverRev',
            'resolved_at': nowIso,
          },
          where: 'id = ?',
          whereArgs: [conflictId],
        );
      } else {
        // Keep Local: mark blocked conflicting outbox item back to retry with updated base_revision
        // and fresh idempotency_key so the server accepts the user's chosen local state cleanly.
        final pending = await txn.query(
          'sync_outbox',
          where:
              "owner_id = ? AND entity_type = ? AND entity_id = ? AND status != 'acknowledged'",
          whereArgs: [ownerId, entityType, entityId],
          orderBy: 'created_at ASC, rowid ASC',
        );
        if (pending.isNotEmpty) {
          for (var i = 0; i < pending.length; i++) {
            await txn.update(
              'sync_outbox',
              {
                'status': 'retry',
                'attempt_count': 0,
                'next_attempt_at': null,
                'last_error_code': null,
                'base_revision': serverRev + i,
                'idempotency_key': _uuid.v4(),
                'updated_at': nowIso,
              },
              where: 'id = ?',
              whereArgs: [pending[i]['id']],
            );
          }
        } else {
          final links = await txn.query(
            'sync_account_links',
            columns: ['device_id'],
            where: 'local_owner_id = ?',
            whereArgs: [ownerId],
            limit: 1,
          );
          if (links.isNotEmpty) {
            final newKey = _uuid.v4();
            await txn.insert('sync_outbox', {
              'id': newKey,
              'owner_id': ownerId,
              'device_id': links.single['device_id'],
              'entity_type': entityType,
              'entity_id': entityId,
              'operation': conflict['local_operation'],
              'payload_version': 1,
              'payload_json': conflict['local_payload_json'],
              'idempotency_key': newKey,
              'status': 'retry',
              'attempt_count': 0,
              'created_at': nowIso,
              'updated_at': nowIso,
              'base_revision': serverRev,
            });
          }
        }
        await txn.update(
          'sync_conflicts',
          {
            'status': 'resolved_keep_local',
            'resolution_note':
                'Re-queued local version on top of revision $serverRev',
            'resolved_at': nowIso,
          },
          where: 'id = ?',
          whereArgs: [conflictId],
        );
      }
    });
  }

  Future<bool> _applyChange(
    Transaction txn,
    String ownerId,
    Map<String, dynamic> change,
    Map<String, dynamic>? payload,
  ) async {
    final entityType = change['entityType'] as String;
    final id = change['entityId'] as String;
    final isTombstone = change['operation'] == 'tombstone' || payload == null;

    if (entityType == 'category') {
      if (isTombstone) {
        await txn.delete('categories', where: 'id = ?', whereArgs: [id]);
        return true;
      }
      final parentId = payload['parentId'] as String?;
      if (parentId == id) return false;
      if (parentId != null && parentId.isNotEmpty) {
        final visited = <String>{id};
        String? ancestorId = parentId;
        while (ancestorId != null && ancestorId.isNotEmpty) {
          if (!visited.add(ancestorId)) return false;
          final parentRows = await txn.query(
            'categories',
            columns: ['parent_id'],
            where: 'id = ?',
            whereArgs: [ancestorId],
            limit: 1,
          );
          if (parentRows.isEmpty) return false;
          ancestorId = parentRows.single['parent_id'] as String?;
        }
      }
      final existing = await txn.query(
        'categories',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      final values = {
        'id': id,
        'name': payload['name'],
        'type': payload['type'],
        'icon': payload['icon'],
        'color': payload['color'],
        'parent_id': parentId,
      };
      if (existing.isEmpty) {
        await txn.insert(
          'categories',
          values,
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
      } else {
        await txn.update(
          'categories',
          values,
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      return true;
    }

    if (entityType == 'account') {
      if (isTombstone) {
        await txn.update(
          'accounts',
          {'is_deleted': 1},
          where: 'id = ?',
          whereArgs: [id],
        );
        return true;
      }
      final currency = payload['currencyCode'] as String;
      final opening = _minorToDecimal(
        (payload['openingBalanceMinor'] as num).toInt(),
        currency,
      );
      final existing = await txn.query(
        'accounts',
        columns: ['id', 'opening_balance', 'current_balance', 'account_token'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (existing.isEmpty) {
        await txn.insert('accounts', {
          'id': id,
          'user_id': ownerId,
          'account_token': CryptoUtils.generateAccountToken(),
          'name': payload['name'],
          'type': payload['type'],
          'institution': payload['institution'],
          'masked_reference': payload['maskedReference'],
          'currency': currency,
          'opening_balance': opening,
          'current_balance': opening,
          'status': payload['status'] ?? 'active',
          'credit_limit': payload['creditLimitMinor'] != null
              ? _minorToDecimal(
                  (payload['creditLimitMinor'] as num).toInt(),
                  currency,
                )
              : 0.0,
          'interest_rate': (payload['interestRate'] as num?)?.toDouble() ?? 0.0,
          'opened_at': payload['openedAt'],
          'notes': payload['notes'],
          'is_deleted': 0,
        });
      } else {
        final token = existing.single['account_token'] as String?;
        await txn.update(
          'accounts',
          {
            'user_id': ownerId,
            'name': payload['name'],
            'type': payload['type'],
            'institution': payload['institution'],
            'masked_reference': payload['maskedReference'],
            'status': payload['status'] ?? 'active',
            'credit_limit': payload['creditLimitMinor'] != null
                ? _minorToDecimal(
                    (payload['creditLimitMinor'] as num).toInt(),
                    currency,
                  )
                : 0.0,
            'interest_rate':
                (payload['interestRate'] as num?)?.toDouble() ?? 0.0,
            'opened_at': payload['openedAt'],
            'notes': payload['notes'],
            if (token == null || token.isEmpty)
              'account_token': CryptoUtils.generateAccountToken(),
          },
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      return true;
    }

    if (entityType == 'budget') {
      if (isTombstone) {
        await txn.update(
          'budgets',
          {'is_deleted': 1, 'sync_status': 'local_only'},
          where: 'id = ?',
          whereArgs: [id],
        );
        return true;
      }

      if (entityType == 'loan') {
        if (isTombstone) {
          await txn.delete('loans', where: 'id = ?', whereArgs: [id]);
          return true;
        }
        final currency = payload['currencyCode'] as String;
        final values = {
          'id': id,
          'account_id': payload['accountId'],
          'borrower_lender_name': payload['borrowerLenderName'],
          'loan_type': (payload['loanType'] as String).toLowerCase(),
          'principal': _minorToDecimal(
            (payload['principalMinor'] as num).toInt(),
            currency,
          ),
          'outstanding_balance': _minorToDecimal(
            (payload['outstandingMinor'] as num).toInt(),
            currency,
          ),
          'interest_rate': (payload['interestRate'] as num?)?.toDouble() ?? 0.0,
          'is_flexible_interest': payload['flexibleInterest'] == true ? 1 : 0,
          'term_months': payload['termMonths'] ?? 12,
          'emi_amount': _minorToDecimal(
            (payload['emiAmountMinor'] as num?)?.toInt() ?? 0,
            currency,
          ),
          'start_date': payload['startDate'],
          'status': (payload['status'] as String).toLowerCase(),
        };
        final existing = await txn.query(
          'loans',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert('loans', values);
        } else {
          await txn.update('loans', values, where: 'id = ?', whereArgs: [id]);
        }
        return true;
      }

      if (entityType == 'financial_goal') {
        if (isTombstone) {
          await txn.delete('financial_goals', where: 'id = ?', whereArgs: [id]);
          return true;
        }
        final currency = payload['currencyCode'] as String;
        final values = {
          'id': id,
          'name': payload['name'],
          'target_amount': _minorToDecimal(
            (payload['targetMinor'] as num).toInt(),
            currency,
          ),
          'current_amount': _minorToDecimal(
            (payload['currentMinor'] as num).toInt(),
            currency,
          ),
          'target_date': payload['targetDate'],
          'linked_account_id': payload['linkedAccountId'],
          'icon': payload['icon'] ?? 'savings',
          'is_completed': payload['completed'] == true ? 1 : 0,
        };
        final existing = await txn.query(
          'financial_goals',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert('financial_goals', values);
        } else {
          await txn.update(
            'financial_goals',
            values,
            where: 'id = ?',
            whereArgs: [id],
          );
        }
        return true;
      }

      if (entityType == 'investment') {
        if (isTombstone) {
          await txn.delete('investments', where: 'id = ?', whereArgs: [id]);
          return true;
        }

        if (entityType == 'recurring_transaction') {
          if (isTombstone) {
            await txn.delete(
              'recurring_transactions',
              where: 'id = ?',
              whereArgs: [id],
            );
            return true;
          }
          final currency = payload['currencyCode'] as String;
          final values = {
            'id': id,
            'title': payload['title'],
            'source_account_id': payload['sourceAccountId'],
            'destination_account_id': payload['destinationAccountId'],
            'type': (payload['type'] as String).toLowerCase(),
            'category_id': payload['categoryId'],
            'amount': _minorToDecimal(
              (payload['amountMinor'] as num).toInt(),
              currency,
            ),
            'frequency': (payload['frequency'] as String).toLowerCase(),
            'start_date': payload['startDate'],
            'end_date': payload['endDate'],
            'next_execution_date': payload['nextExecutionDate'],
            'is_active': payload['active'] == false ? 0 : 1,
            'is_flexible_amount': payload['flexibleAmount'] == true ? 1 : 0,
            'interval_count': payload['intervalCount'] ?? 1,
            'interval_unit': payload['intervalUnit'] ?? 'months',
          };
          final existing = await txn.query(
            'recurring_transactions',
            where: 'id = ?',
            whereArgs: [id],
            limit: 1,
          );
          if (existing.isEmpty) {
            await txn.insert('recurring_transactions', values);
          } else {
            await txn.update(
              'recurring_transactions',
              values,
              where: 'id = ?',
              whereArgs: [id],
            );
          }
          return true;
        }
        final currency = payload['currencyCode'] as String;
        final now = _nowProvider().toIso8601String();
        final values = {
          'id': id,
          'name': payload['name'],
          'type': (payload['type'] as String).toLowerCase(),
          'account_id': payload['accountId'],
          'invested_amount': _minorToDecimal(
            (payload['investedMinor'] as num).toInt(),
            currency,
          ),
          'current_value': _minorToDecimal(
            (payload['currentValueMinor'] as num).toInt(),
            currency,
          ),
          'expected_return_rate':
              (payload['expectedReturnRate'] as num?)?.toDouble() ?? 0.0,
          'start_date': payload['startDate'],
          'maturity_date': payload['maturityDate'],
          'frequency': payload['frequency'],
          'maturity_amount': payload['maturityAmountMinor'] == null
              ? null
              : _minorToDecimal(
                  (payload['maturityAmountMinor'] as num).toInt(),
                  currency,
                ),
          'notes': payload['notes'],
          'status': (payload['status'] as String).toLowerCase(),
          'created_at': now,
          'updated_at': now,
          'is_deleted': 0,
        };
        final existing = await txn.query(
          'investments',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert('investments', values);
        } else {
          await txn.update(
            'investments',
            values,
            where: 'id = ?',
            whereArgs: [id],
          );
        }
        return true;
      }
      final currency = payload['currencyCode'] as String;
      final amountMinor = (payload['amountLimitMinor'] as num).toInt();
      final amount = _minorToDecimal(amountMinor, currency);
      final existing = await txn.query(
        'budgets',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      final values = {
        'id': id,
        'owner_id': ownerId,
        'name': payload['name'],
        'category_id': payload['categoryId'],
        'account_id': payload['accountId'],
        'currency_code': currency,
        'scope': (payload['scope'] as String).toLowerCase(),
        'period_type': (payload['periodType'] as String).toLowerCase(),
        'amount_limit': amount,
        'amount_limit_minor': amountMinor,
        'start_date': (payload['startDate'] as String).length >= 10
            ? (payload['startDate'] as String).substring(0, 10)
            : payload['startDate'],
        'end_date': (payload['endDate'] as String).length >= 10
            ? (payload['endDate'] as String).substring(0, 10)
            : payload['endDate'],
        'is_recurring': payload['recurring'] == true ? 1 : 0,
        'is_deleted': 0,
        'sync_status': 'sync_ready',
      };
      if (existing.isEmpty) {
        await txn.insert('budgets', values);
      } else {
        await txn.update('budgets', values, where: 'id = ?', whereArgs: [id]);
      }
      return true;
    }

    // Transaction apply with atomic balance delta maintenance & idempotent tombstone safety
    final existingRows = await txn.query(
      'transactions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    final existing = existingRows.isEmpty ? null : existingRows.first;

    if (isTombstone) {
      if (existing != null && (existing['is_deleted'] as int? ?? 0) == 0) {
        await _applyTransactionBalanceDelta(
          txn,
          type: existing['type'] as String,
          status: (existing['status'] as String?) ?? 'completed',
          sourceAccountId: existing['source_account_id'] as String,
          destinationAccountId: existing['destination_account_id'] as String?,
          amount: (existing['amount'] as num).toDouble(),
          ownerId: ownerId,
          isReversal: true,
        );
        await txn.update(
          'transactions',
          {'is_deleted': 1, 'updated_at': _nowProvider().toIso8601String()},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      return true;
    }

    final currency = payload['currencyCode'] as String;
    final amount = _minorToDecimal(
      (payload['amountMinor'] as num).toInt(),
      currency,
    );
    final type = payload['type'] as String;
    final status = (payload['status'] as String?) ?? 'completed';
    final sourceId = payload['sourceAccountId'] as String;
    final destId = payload['destinationAccountId'] as String?;
    final occurredAt =
        (payload['occurredAtUtc'] as String?) ??
        _nowProvider().toIso8601String();
    final txValues = {
      'id': id,
      'source_account_id': sourceId,
      'destination_account_id': destId,
      'type': type,
      'category_id': payload['categoryId'],
      'amount': amount,
      'date': payload['localDate'],
      'description': payload['description'],
      'payee_payer': payload['payeePayer'],
      'payment_method': payload['paymentMethod'],
      'reference_number': payload['referenceNumber'],
      'status': status,
      'notes': payload['notes'],
      'is_deleted': 0,
      'created_at': occurredAt,
      'updated_at': occurredAt,
    };

    if (existing != null) {
      if ((existing['is_deleted'] as int? ?? 0) == 0) {
        await _applyTransactionBalanceDelta(
          txn,
          type: existing['type'] as String,
          status: (existing['status'] as String?) ?? 'completed',
          sourceAccountId: existing['source_account_id'] as String,
          destinationAccountId: existing['destination_account_id'] as String?,
          amount: (existing['amount'] as num).toDouble(),
          ownerId: ownerId,
          isReversal: true,
        );
      }
      await txn.update(
        'transactions',
        txValues,
        where: 'id = ?',
        whereArgs: [id],
      );
    } else {
      await txn.insert('transactions', txValues);
    }

    await _applyTransactionBalanceDelta(
      txn,
      type: type,
      status: status,
      sourceAccountId: sourceId,
      destinationAccountId: destId,
      amount: amount,
      currencyCode: currency,
      ownerId: ownerId,
      isReversal: false,
    );
    return true;
  }

  Future<void> _applyTransactionBalanceDelta(
    Transaction txn, {
    required String type,
    required String status,
    required String sourceAccountId,
    required String? destinationAccountId,
    required double amount,
    String? currencyCode,
    required String ownerId,
    required bool isReversal,
  }) async {
    if (status.toLowerCase() != 'completed') return;
    final sourceRows = await txn.query(
      'accounts',
      columns: ['currency', 'user_id'],
      where: 'id = ?',
      whereArgs: [sourceAccountId],
      limit: 1,
    );
    if (sourceRows.isEmpty) {
      throw StateError(
        'Referenced source account $sourceAccountId does not exist.',
      );
    }
    final sourceCurrency =
        currencyCode ?? sourceRows.single['currency'] as String;
    final baseMinor = CurrencyAmount.toMinorUnits(amount, sourceCurrency);
    final signedMinor = isReversal ? -baseMinor : baseMinor;
    switch (type.toLowerCase()) {
      case 'income':
      case 'refund':
      case 'adjustment':
        await CurrencyAmount.applySqliteBalanceDelta(
          txn,
          accountId: sourceAccountId,
          currencyCode: sourceCurrency,
          deltaMinor: signedMinor,
        );
        break;
      case 'expense':
      case 'reversal':
        await CurrencyAmount.applySqliteBalanceDelta(
          txn,
          accountId: sourceAccountId,
          currencyCode: sourceCurrency,
          deltaMinor: -signedMinor,
        );
        break;
      case 'transfer':
        if (destinationAccountId == null || destinationAccountId.isEmpty) {
          throw StateError(
            'A synchronized transfer must include a destination account.',
          );
        }
        final destinationRows = await txn.query(
          'accounts',
          columns: ['currency', 'user_id'],
          where: 'id = ?',
          whereArgs: [destinationAccountId],
          limit: 1,
        );
        if (destinationRows.isEmpty ||
            (destinationRows.single['currency'] as String).toUpperCase() !=
                sourceCurrency.toUpperCase() ||
            destinationRows.single['user_id'] != sourceRows.single['user_id']) {
          throw StateError(
            'Synchronized transfer accounts must have the same owner and currency.',
          );
        }
        await CurrencyAmount.applySqliteBalanceDelta(
          txn,
          accountId: sourceAccountId,
          currencyCode: sourceCurrency,
          deltaMinor: -signedMinor,
        );
        await CurrencyAmount.applySqliteBalanceDelta(
          txn,
          accountId: destinationAccountId,
          currencyCode: sourceCurrency,
          deltaMinor: signedMinor,
        );
        break;
    }
  }

  double _minorToDecimal(int minor, String currency) {
    return CurrencyAmount.fromMinorUnits(minor, currency);
  }
}

class _PullPageResult {
  final int appliedOrCheckedCount;
  final bool hasMore;
  const _PullPageResult(this.appliedOrCheckedCount, this.hasMore);
}
