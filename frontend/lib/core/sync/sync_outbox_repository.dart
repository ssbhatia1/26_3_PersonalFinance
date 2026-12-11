import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

class SyncOutboxRepository {
  const SyncOutboxRepository();

  static const _uuid = Uuid();
  static const _entityTypes = {
    'account',
    'category',
    'transaction',
    'budget',
    'recurring_transaction',
    'payment_record',
    'loan',
    'loan_repayment',
    'financial_goal',
    'investment',
    'attachment',
    'setting',
  };
  static const _operations = {'create', 'update', 'delete'};

  static String localDate(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  Future<String?> enqueueLinkedMutation({
    required Transaction transaction,
    required String? localOwnerId,
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, Object?> payload,
    int payloadVersion = 1,
  }) async {
    if (localOwnerId == null || localOwnerId.isEmpty) return null;

    final links = await transaction.query(
      'sync_account_links',
      columns: ['device_id'],
      where: 'local_owner_id = ?',
      whereArgs: [localOwnerId],
      limit: 1,
    );
    if (links.isEmpty) return null;

    final syncState = await transaction.query(
      'sync_state',
      columns: ['server_revision'],
      where: 'owner_id = ? AND entity_type = ? AND entity_id = ?',
      whereArgs: [localOwnerId, entityType, entityId],
      limit: 1,
    );
    if (syncState.isEmpty && operation == 'delete') return null;

    return enqueueMutation(
      transaction: transaction,
      ownerId: localOwnerId,
      deviceId: links.single['device_id'] as String,
      entityType: entityType,
      entityId: entityId,
      operation: syncState.isEmpty && operation == 'update'
          ? 'create'
          : operation,
      payload: payload,
      payloadVersion: payloadVersion,
    );
  }

  Future<String> enqueueMutation({
    required Transaction transaction,
    required String ownerId,
    required String deviceId,
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, Object?> payload,
    int payloadVersion = 1,
  }) async {
    if (!_entityTypes.contains(entityType)) {
      throw ArgumentError.value(entityType, 'entityType');
    }
    if (!_operations.contains(operation)) {
      throw ArgumentError.value(operation, 'operation');
    }
    if (payloadVersion < 1) {
      throw ArgumentError.value(payloadVersion, 'payloadVersion');
    }

    final mutationId = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    final stateRows = await transaction.query(
      'sync_state',
      columns: ['local_revision', 'server_revision'],
      where: 'owner_id = ? AND entity_type = ? AND entity_id = ?',
      whereArgs: [ownerId, entityType, entityId],
      limit: 1,
    );
    final state = stateRows.isEmpty ? null : stateRows.single;
    final serverRevision = state?['server_revision'] as int? ?? 0;
    final pendingRows = await transaction.query(
      'sync_outbox',
      columns: ['id'],
      where:
          'owner_id = ? AND entity_type = ? AND entity_id = ? AND status != ?',
      whereArgs: [ownerId, entityType, entityId, 'acknowledged'],
    );
    final baseRevision = serverRevision + pendingRows.length;

    await transaction.insert('sync_outbox', {
      'id': mutationId,
      'owner_id': ownerId,
      'device_id': deviceId,
      'entity_type': entityType,
      'entity_id': entityId,
      'operation': operation,
      'payload_version': payloadVersion,
      'payload_json': jsonEncode(payload),
      'idempotency_key': mutationId,
      'status': 'pending',
      'attempt_count': 0,
      'created_at': now,
      'updated_at': now,
      'base_revision': baseRevision,
    });

    if (state == null) {
      await transaction.insert('sync_state', {
        'owner_id': ownerId,
        'entity_type': entityType,
        'entity_id': entityId,
        'local_revision': 1,
        'server_revision': serverRevision,
        'last_mutation_id': mutationId,
      });
    } else {
      await transaction.update(
        'sync_state',
        {
          'local_revision': (state['local_revision'] as int) + 1,
          'last_mutation_id': mutationId,
        },
        where: 'owner_id = ? AND entity_type = ? AND entity_id = ?',
        whereArgs: [ownerId, entityType, entityId],
      );
    }

    return mutationId;
  }
}
