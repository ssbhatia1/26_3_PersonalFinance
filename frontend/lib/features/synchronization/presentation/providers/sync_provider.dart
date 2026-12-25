import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../../../core/sync/backend_session_storage.dart';
import '../../../../core/sync/backend_sync_client.dart';
import '../../../../core/sync/sync_coordinator.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../categories/presentation/providers/category_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';

enum SyncUiPhase {
  localOnly,
  ready,
  syncing,
  authExpired,
  offlineRetry,
  needsAttention,
}

class SyncConflictItem {
  final String id;
  final String entityType;
  final String entityId;
  final String conflictType;
  final String localOperation;
  final String remoteOperation;
  final String localPayloadJson;
  final String? remotePayloadJson;
  final int localBaseRevision;
  final int serverRevision;
  final String createdAt;

  const SyncConflictItem({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.conflictType,
    required this.localOperation,
    required this.remoteOperation,
    required this.localPayloadJson,
    this.remotePayloadJson,
    required this.localBaseRevision,
    required this.serverRevision,
    required this.createdAt,
  });
}

class SyncBlockedItem {
  final String id;
  final String entityType;
  final String entityId;
  final String operation;
  final String errorCode;
  final int attemptCount;
  final String updatedAt;

  const SyncBlockedItem({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.errorCode,
    required this.attemptCount,
    required this.updatedAt,
  });

  String get explanation {
    switch (errorCode) {
      case 'UNSUPPORTED_ENTITY':
        return 'Record type "$entityType" is preserved locally because the server sync slice currently accepts categories, accounts, and transactions.';
      case 'AUTH_REQUIRED':
        return 'Backend session expired or requires sign-in before this record can push.';
      case 'CONFLICT':
        return 'Server revision advanced on another device. Resolve the conflict below.';
      case 'MAX_RETRIES_EXCEEDED':
        return 'Automatic retry limit reached after transient failures. Tap Retry to re-queue safely.';
      default:
        return 'Sync paused ($errorCode). Local record remains intact and retryable.';
    }
  }
}

class SyncOverviewState {
  final bool isLoading;
  final bool isSyncing;
  final SyncUiPhase phase;
  final String? localOwnerId;
  final bool isLinked;
  final String? remoteOwnerId;
  final String? remoteEmail;
  final String? deviceId;
  final String? baseUrl;
  final DateTime? lastSyncedAt;
  final String? lastError;
  final int pendingCount;
  final int retryCount;
  final int blockedUnsupportedCount;
  final int blockedFailedCount;
  final int conflictCount;
  final int acknowledgedCount;
  final List<SyncBlockedItem> blockedItems;
  final List<SyncConflictItem> openConflicts;
  final List<Map<String, dynamic>> registeredDevices;

  const SyncOverviewState({
    this.isLoading = false,
    this.isSyncing = false,
    this.phase = SyncUiPhase.localOnly,
    this.localOwnerId,
    this.isLinked = false,
    this.remoteOwnerId,
    this.remoteEmail,
    this.deviceId,
    this.baseUrl,
    this.lastSyncedAt,
    this.lastError,
    this.pendingCount = 0,
    this.retryCount = 0,
    this.blockedUnsupportedCount = 0,
    this.blockedFailedCount = 0,
    this.conflictCount = 0,
    this.acknowledgedCount = 0,
    this.blockedItems = const [],
    this.openConflicts = const [],
    this.registeredDevices = const [],
  });

  int get totalBlockedCount => blockedUnsupportedCount + blockedFailedCount;

  String get phaseLabel {
    switch (phase) {
      case SyncUiPhase.localOnly:
        return 'Local-only (Unlinked)';
      case SyncUiPhase.ready:
        return 'Connected & Ready';
      case SyncUiPhase.syncing:
        return 'Synchronizing...';
      case SyncUiPhase.authExpired:
        return 'Authentication Required';
      case SyncUiPhase.offlineRetry:
        return 'Offline / Retry Queued';
      case SyncUiPhase.needsAttention:
        return 'Needs Attention';
    }
  }

  SyncOverviewState copyWith({
    bool? isLoading,
    bool? isSyncing,
    SyncUiPhase? phase,
    String? localOwnerId,
    bool? isLinked,
    String? remoteOwnerId,
    String? remoteEmail,
    String? deviceId,
    String? baseUrl,
    DateTime? lastSyncedAt,
    String? lastError,
    bool clearLastError = false,
    int? pendingCount,
    int? retryCount,
    int? blockedUnsupportedCount,
    int? blockedFailedCount,
    int? conflictCount,
    int? acknowledgedCount,
    List<SyncBlockedItem>? blockedItems,
    List<SyncConflictItem>? openConflicts,
    List<Map<String, dynamic>>? registeredDevices,
  }) {
    return SyncOverviewState(
      isLoading: isLoading ?? this.isLoading,
      isSyncing: isSyncing ?? this.isSyncing,
      phase: phase ?? this.phase,
      localOwnerId: localOwnerId ?? this.localOwnerId,
      isLinked: isLinked ?? this.isLinked,
      remoteOwnerId: remoteOwnerId ?? this.remoteOwnerId,
      remoteEmail: remoteEmail ?? this.remoteEmail,
      deviceId: deviceId ?? this.deviceId,
      baseUrl: baseUrl ?? this.baseUrl,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      pendingCount: pendingCount ?? this.pendingCount,
      retryCount: retryCount ?? this.retryCount,
      blockedUnsupportedCount:
          blockedUnsupportedCount ?? this.blockedUnsupportedCount,
      blockedFailedCount: blockedFailedCount ?? this.blockedFailedCount,
      conflictCount: conflictCount ?? this.conflictCount,
      acknowledgedCount: acknowledgedCount ?? this.acknowledgedCount,
      blockedItems: blockedItems ?? this.blockedItems,
      openConflicts: openConflicts ?? this.openConflicts,
      registeredDevices: registeredDevices ?? this.registeredDevices,
    );
  }
}

typedef SyncBackendClientFactory =
    BackendSyncClient Function(
      BackendSyncSession session,
      BackendSessionStorage sessionStorage,
    );

final syncBackendClientFactoryProvider = Provider<SyncBackendClientFactory>(
  (ref) =>
      (session, sessionStorage) => BackendSyncClient.forSession(
        initialSession: session,
        sessionStorage: sessionStorage,
      ),
);

class SyncNotifier extends Notifier<SyncOverviewState> {
  bool _syncInFlight = false;
  bool _disposed = false;
  Future<SyncRunResult?>? _syncFlight;

  @override
  SyncOverviewState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
    });
    final ownerId = ref.watch(authProvider.select((s) => s.user?.id));
    Future.microtask(() => refreshStatus(ownerIdOverride: ownerId));
    return SyncOverviewState(isLoading: true, localOwnerId: ownerId);
  }

  Future<String?> _resolveOwnerId([String? override]) async {
    if (override != null && override.isNotEmpty) return override;
    final authUser = ref.read(authProvider).user;
    if (authUser != null) return authUser.id;
    final db = await ref.read(appDatabaseProvider).database;
    final links = await db.query(
      'sync_account_links',
      columns: ['local_owner_id'],
      limit: 1,
    );
    if (links.isNotEmpty) {
      return links.single['local_owner_id'] as String?;
    }
    return null;
  }

  Future<BackendSyncClient?> _profileClient(String localOwnerId) async {
    final db = await ref.read(appDatabaseProvider).database;
    final links = await db.query(
      'sync_account_links',
      where: 'local_owner_id = ?',
      whereArgs: [localOwnerId],
      limit: 1,
    );
    final sessionStorage = ref.read(backendSessionStorageProvider);
    if (links.isEmpty) {
      if (await sessionStorage.readSession(localOwnerId) != null) {
        throw StateError(
          'A backend session exists without a local account mapping.',
        );
      }
      return null;
    }
    final remoteOwnerId = links.single['remote_owner_id'] as String?;
    final session = await sessionStorage.readSession(localOwnerId);
    final linkedBaseUrl = links.single['backend_base_url'] as String?;
    if (remoteOwnerId == null ||
        session == null ||
        session.remoteOwnerId != remoteOwnerId ||
        (linkedBaseUrl != null && linkedBaseUrl != session.baseUrl)) {
      throw StateError('The linked backend identity could not be verified.');
    }
    return _createBackendClient(session, sessionStorage);
  }

  BackendSyncClient _createBackendClient(
    BackendSyncSession session,
    BackendSessionStorage sessionStorage,
  ) => ref.read(syncBackendClientFactoryProvider)(session, sessionStorage);

  Future<Map<String, dynamic>?> loadLinkedProfile(String localOwnerId) async {
    final client = await _profileClient(localOwnerId);
    if (client == null) return null;
    final profile = await client.getMyProfile();
    final links = await (await ref.read(appDatabaseProvider).database).query(
      'sync_account_links',
      columns: ['remote_owner_id'],
      where: 'local_owner_id = ?',
      whereArgs: [localOwnerId],
      limit: 1,
    );
    if (links.isEmpty || profile['id'] != links.single['remote_owner_id']) {
      throw StateError(
        'Backend profile identity does not match the local account link.',
      );
    }
    return profile;
  }

  Future<void> _verifyBackendProfileIdentity(
    BackendSyncClient client,
    String expectedRemoteOwnerId,
  ) async {
    final profile = await client.getMyProfile();
    if (profile['id'] != expectedRemoteOwnerId) {
      throw StateError(
        'Backend profile identity does not match the local account link.',
      );
    }
  }

  Future<void> updateLinkedProfile({
    required String localOwnerId,
    required String fullName,
    required String email,
    required String username,
  }) async {
    final client = await _profileClient(localOwnerId);
    if (client == null) return;
    final db = await ref.read(appDatabaseProvider).database;
    try {
      final link = await db.query(
        'sync_account_links',
        columns: ['remote_owner_id'],
        where: 'local_owner_id = ?',
        whereArgs: [localOwnerId],
        limit: 1,
      );
      if (link.isEmpty || link.single['remote_owner_id'] is! String) {
        throw StateError(
          'Backend profile identity does not match the local account link.',
        );
      }
      await _verifyBackendProfileIdentity(
        client,
        link.single['remote_owner_id'] as String,
      );
      await client.updateMyProfile(
        fullName: fullName,
        email: email,
        username: username,
      );
      await db.delete(
        'settings',
        where: 'key = ?',
        whereArgs: ['pending_profile_update_$localOwnerId'],
      );
    } on SyncHttpException catch (error) {
      if (!error.isRetryable) rethrow;
      await db.insert('settings', {
        'key': 'pending_profile_update_$localOwnerId',
        'value': jsonEncode({
          'fullName': fullName,
          'email': email,
          'username': username,
        }),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } on SocketException {
      await db.insert('settings', {
        'key': 'pending_profile_update_$localOwnerId',
        'value': jsonEncode({
          'fullName': fullName,
          'email': email,
          'username': username,
        }),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } on TimeoutException {
      await db.insert('settings', {
        'key': 'pending_profile_update_$localOwnerId',
        'value': jsonEncode({
          'fullName': fullName,
          'email': email,
          'username': username,
        }),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<bool> changeLinkedPassword({
    required String localOwnerId,
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final client = await _profileClient(localOwnerId);
    if (client == null) return false;
    final db = await ref.read(appDatabaseProvider).database;
    final links = await db.query(
      'sync_account_links',
      columns: ['remote_owner_id'],
      where: 'local_owner_id = ?',
      whereArgs: [localOwnerId],
      limit: 1,
    );
    if (links.isEmpty || links.single['remote_owner_id'] is! String) {
      throw StateError('The linked backend identity could not be verified.');
    }
    await _verifyBackendProfileIdentity(
      client,
      links.single['remote_owner_id'] as String,
    );
    await client.changeMyPassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
      confirmPassword: confirmPassword,
    );
    return true;
  }

  Future<void> refreshStatus({String? ownerIdOverride}) async {
    try {
      final db = await ref.read(appDatabaseProvider).database;
      final ownerId = await _resolveOwnerId(ownerIdOverride);
      final whereOwner = ownerId != null ? 'owner_id = ?' : '1 = 1';
      final argsOwner = ownerId != null ? [ownerId] : const <Object?>[];

      final pending =
          Sqflite.firstIntValue(
            await db.rawQuery(
              "SELECT COUNT(*) FROM sync_outbox WHERE $whereOwner AND status IN ('pending', 'retry', 'in_flight')",
              argsOwner,
            ),
          ) ??
          0;
      final retry =
          Sqflite.firstIntValue(
            await db.rawQuery(
              "SELECT COUNT(*) FROM sync_outbox WHERE $whereOwner AND status = 'retry'",
              argsOwner,
            ),
          ) ??
          0;
      final blockedUnsupported =
          Sqflite.firstIntValue(
            await db.rawQuery(
              "SELECT COUNT(*) FROM sync_outbox WHERE $whereOwner AND status = 'blocked' AND last_error_code = 'UNSUPPORTED_ENTITY'",
              argsOwner,
            ),
          ) ??
          0;
      final blockedFailed =
          Sqflite.firstIntValue(
            await db.rawQuery(
              "SELECT COUNT(*) FROM sync_outbox WHERE $whereOwner AND status = 'blocked' AND (last_error_code IS NULL OR last_error_code NOT IN ('UNSUPPORTED_ENTITY', 'CONFLICT'))",
              argsOwner,
            ),
          ) ??
          0;
      final acknowledged =
          Sqflite.firstIntValue(
            await db.rawQuery(
              "SELECT COUNT(*) FROM sync_outbox WHERE $whereOwner AND status = 'acknowledged'",
              argsOwner,
            ),
          ) ??
          0;
      final conflictsRows = await db.query(
        'sync_conflicts',
        where: ownerId != null
            ? "owner_id = ? AND status = 'open'"
            : "status = 'open'",
        whereArgs: ownerId != null ? [ownerId] : null,
        orderBy: 'created_at DESC',
      );
      final blockedRows = await db.query(
        'sync_outbox',
        where: ownerId != null
            ? "owner_id = ? AND status = 'blocked'"
            : "status = 'blocked'",
        whereArgs: ownerId != null ? [ownerId] : null,
        orderBy: 'updated_at DESC',
        limit: 50,
      );

      Map<String, Object?>? link;
      if (ownerId != null) {
        final links = await db.query(
          'sync_account_links',
          where: 'local_owner_id = ?',
          whereArgs: [ownerId],
          limit: 1,
        );
        if (links.isNotEmpty) link = links.first;
      }

      BackendSyncSession? session;
      if (ownerId != null) {
        session = await ref
            .read(backendSessionStorageProvider)
            .readSession(ownerId);
      }

      final hasAuthError = blockedRows.any(
        (r) => r['last_error_code'] == 'AUTH_REQUIRED',
      );
      final lastSyncedRaw = link?['last_synced_at'] as String?;
      final lastSyncError = link?['last_sync_error'] as String?;
      final isLinked = link != null;

      SyncUiPhase phase;
      if (_syncInFlight) {
        phase = SyncUiPhase.syncing;
      } else if (!isLinked) {
        phase = SyncUiPhase.localOnly;
      } else if (hasAuthError) {
        phase = SyncUiPhase.authExpired;
      } else if (conflictsRows.isNotEmpty ||
          blockedFailed > 0 ||
          blockedUnsupported > 0) {
        phase = SyncUiPhase.needsAttention;
      } else if (retry > 0) {
        phase = SyncUiPhase.offlineRetry;
      } else {
        phase = SyncUiPhase.ready;
      }

      if (_disposed || !ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        isSyncing: _syncInFlight,
        phase: phase,
        localOwnerId: ownerId,
        isLinked: isLinked,
        remoteOwnerId: link?['remote_owner_id'] as String?,
        remoteEmail: session?.remoteEmail,
        deviceId: (link?['device_id'] as String?) ?? session?.deviceId,
        baseUrl: (link?['backend_base_url'] as String?) ?? session?.baseUrl,
        lastSyncedAt: lastSyncedRaw == null
            ? null
            : DateTime.tryParse(lastSyncedRaw)?.toLocal(),
        lastError: lastSyncError,
        clearLastError: lastSyncError == null,
        pendingCount: pending,
        retryCount: retry,
        blockedUnsupportedCount: blockedUnsupported,
        blockedFailedCount: blockedFailed,
        conflictCount: conflictsRows.length,
        acknowledgedCount: acknowledged,
        blockedItems: blockedRows
            .map(
              (r) => SyncBlockedItem(
                id: r['id'] as String,
                entityType: r['entity_type'] as String,
                entityId: r['entity_id'] as String,
                operation: r['operation'] as String,
                errorCode: (r['last_error_code'] as String?) ?? 'BLOCKED',
                attemptCount: (r['attempt_count'] as num?)?.toInt() ?? 0,
                updatedAt: r['updated_at'] as String,
              ),
            )
            .toList(),
        openConflicts: conflictsRows
            .map(
              (r) => SyncConflictItem(
                id: r['id'] as String,
                entityType: r['entity_type'] as String,
                entityId: r['entity_id'] as String,
                conflictType: r['conflict_type'] as String,
                localOperation: r['local_operation'] as String,
                remoteOperation: r['remote_operation'] as String,
                localPayloadJson: r['local_payload_json'] as String,
                remotePayloadJson: r['remote_payload_json'] as String?,
                localBaseRevision:
                    (r['local_base_revision'] as num?)?.toInt() ?? 0,
                serverRevision: (r['server_revision'] as num?)?.toInt() ?? 0,
                createdAt: r['created_at'] as String,
              ),
            )
            .toList(),
      );
    } catch (e, st) {
      debugPrint('Failed to load sync status: $e\n$st');
      if (_disposed || !ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        lastError: 'Unable to read sync status: $e',
      );
    }
  }

  /// Automatically syncs when linked & authenticated without affecting offline workflows.
  Future<void> syncIfLinkedAndOnline() async {
    if (_disposed) return;
    try {
      final connectivity = await Connectivity().checkConnectivity();
      if (connectivity.every((result) => result == ConnectivityResult.none)) {
        return;
      }
    } catch (_) {
      return;
    }
    if (_disposed) return;
    await synchronizeNow();
  }

  Future<SyncRunResult?> synchronizeNow() {
    if (_disposed) return Future<SyncRunResult?>.value(null);
    final active = _syncFlight;
    if (active != null) return active;

    final work = _performSynchronization();
    _syncFlight = work;
    return work.whenComplete(() {
      if (identical(_syncFlight, work)) _syncFlight = null;
    });
  }

  Future<SyncRunResult?> _performSynchronization() async {
    if (_syncInFlight || _disposed) return null;
    final ownerId = await _resolveOwnerId();
    if (ownerId == null) return null;

    final sessionStorage = ref.read(backendSessionStorageProvider);
    final session = await sessionStorage.readSession(ownerId);
    if (session == null) {
      if (!_disposed && ref.mounted) {
        state = state.copyWith(
          lastError:
              'Link and sign into your backend account before synchronizing.',
          phase: SyncUiPhase.localOnly,
        );
      }
      return null;
    }

    _syncInFlight = true;
    if (!_disposed && ref.mounted) {
      state = state.copyWith(
        isSyncing: true,
        phase: SyncUiPhase.syncing,
        clearLastError: true,
      );
    }

    try {
      final db = await ref.read(appDatabaseProvider).database;
      final client = _createBackendClient(session, sessionStorage);
      final pendingKey = 'pending_profile_update_$ownerId';
      final pendingRows = await db.query(
        'settings',
        where: 'key = ?',
        whereArgs: [pendingKey],
        limit: 1,
      );
      if (pendingRows.isNotEmpty) {
        final payload = Map<String, dynamic>.from(
          jsonDecode(pendingRows.single['value'] as String) as Map,
        );
        final mapping = await db.query(
          'sync_account_links',
          where: 'local_owner_id = ?',
          whereArgs: [ownerId],
          limit: 1,
        );
        if (mapping.isEmpty ||
            mapping.single['remote_owner_id'] != session.remoteOwnerId) {
          throw StateError(
            'Pending profile update does not match the authenticated backend identity.',
          );
        }
        await _verifyBackendProfileIdentity(client, session.remoteOwnerId);
        await client.updateMyProfile(
          fullName: payload['fullName'] as String,
          email: payload['email'] as String,
          username: payload['username'] as String,
        );
        await db.delete('settings', where: 'key = ?', whereArgs: [pendingKey]);
      }
      final coordinator = SyncCoordinator(
        database: db,
        client: client,
        outboxRepository: ref.read(syncOutboxRepositoryProvider),
      );
      final result = await coordinator.synchronize(ownerId);
      if (result.pulledCount > 0) {
        _refreshFinancialProviders();
      }
      await refreshStatus(ownerIdOverride: ownerId);
      if (!_disposed && ref.mounted && result.errorMessage != null) {
        state = state.copyWith(lastError: result.errorMessage);
      }
      return result;
    } catch (e) {
      if (!_disposed && ref.mounted) {
        state = state.copyWith(
          lastError: 'Sync failed cleanly without data loss: $e',
        );
      }
      return null;
    } finally {
      _syncInFlight = false;
      if (!_disposed && ref.mounted) {
        state = state.copyWith(isSyncing: false);
      }
      unawaited(refreshStatus(ownerIdOverride: ownerId));
    }
  }

  Future<void> retryBlockedAndFailed({bool includeUnsupported = false}) async {
    final ownerId = await _resolveOwnerId();
    if (ownerId == null) return;
    final db = await ref.read(appDatabaseProvider).database;
    await ref
        .read(syncOutboxRepositoryProvider)
        .retryBlockedOperations(
          db,
          ownerId: ownerId,
          includeUnsupported: includeUnsupported,
        );
    await synchronizeNow();
  }

  Future<void> resolveConflict({
    required String conflictId,
    required ConflictResolutionChoice choice,
  }) async {
    final ownerId = await _resolveOwnerId();
    if (ownerId == null) return;
    final db = await ref.read(appDatabaseProvider).database;
    final sessionStorage = ref.read(backendSessionStorageProvider);
    final session = await sessionStorage.readSession(ownerId);
    final client = session != null
        ? _createBackendClient(session, sessionStorage)
        : BackendSyncClient(
            baseUri: Uri.parse('http://localhost:8080'),
            accessToken: () => '',
            deviceId: 'local',
          );
    final coordinator = SyncCoordinator(
      database: db,
      client: client,
      outboxRepository: ref.read(syncOutboxRepositoryProvider),
    );
    await coordinator.resolveConflict(conflictId: conflictId, choice: choice);
    _refreshFinancialProviders();
    if (session != null) {
      await synchronizeNow();
    } else {
      await refreshStatus(ownerIdOverride: ownerId);
    }
  }

  Future<bool> linkBackendAccount({
    required String baseUrl,
    required String email,
    required String password,
    String? fullName,
    String? displayName,
    required bool registerMode,
  }) async {
    final ownerId = await _resolveOwnerId();
    if (ownerId == null) return false;
    final sessionStorage = ref.read(backendSessionStorageProvider);
    final deviceId = await sessionStorage.getOrCreateDeviceId(ownerId);
    final platform = SecureBackendSessionStorage.currentPlatform();
    final parsedUri = Uri.parse(baseUrl.trim());

    try {
      final session = registerMode
          ? await BackendSyncClient.register(
              baseUri: parsedUri,
              localOwnerId: ownerId,
              email: email.trim(),
              password: password,
              fullName: (fullName?.trim().isNotEmpty == true)
                  ? fullName!.trim()
                  : email.trim().split('@').first,
              deviceId: deviceId,
              platform: platform,
              displayName: displayName?.trim(),
            )
          : await BackendSyncClient.login(
              baseUri: parsedUri,
              localOwnerId: ownerId,
              email: email.trim(),
              password: password,
              deviceId: deviceId,
              platform: platform,
              displayName: displayName?.trim(),
            );

      await sessionStorage.writeSession(session);
      final db = await ref.read(appDatabaseProvider).database;
      final now = DateTime.now().toUtc().toIso8601String();
      await db.transaction((txn) async {
        await txn.insert('devices', {
          'id': deviceId,
          'owner_id': ownerId,
          'platform': platform,
          'display_name': displayName?.trim() ?? 'This Device',
          'created_at': now,
          'last_seen_at': now,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        final existingLink = await txn.query(
          'sync_account_links',
          where: 'local_owner_id = ?',
          whereArgs: [ownerId],
          limit: 1,
        );
        if (existingLink.isEmpty) {
          await txn.insert('sync_account_links', {
            'local_owner_id': ownerId,
            'remote_owner_id': session.remoteOwnerId,
            'device_id': deviceId,
            'last_pulled_revision': 0,
            'linked_at': now,
            'updated_at': now,
            'backend_base_url': parsedUri.toString(),
          });
        } else {
          await txn.update(
            'sync_account_links',
            {
              'remote_owner_id': session.remoteOwnerId,
              'device_id': deviceId,
              'updated_at': now,
              'backend_base_url': parsedUri.toString(),
              'last_sync_error': null,
            },
            where: 'local_owner_id = ?',
            whereArgs: [ownerId],
          );
        }
      });

      await ref
          .read(syncOutboxRepositoryProvider)
          .retryBlockedOperations(
            db,
            ownerId: ownerId,
            errorCodes: const ['AUTH_REQUIRED'],
          );
      await refreshStatus(ownerIdOverride: ownerId);
      return true;
    } on SyncHttpException catch (e) {
      if (!_disposed && ref.mounted) {
        state = state.copyWith(lastError: e.serverMessage ?? e.toString());
      }
      return false;
    } catch (e) {
      if (!_disposed && ref.mounted) {
        state = state.copyWith(lastError: 'Unable to link backend account: $e');
      }
      return false;
    }
  }

  Future<void> unlinkBackendAccount() async {
    final ownerId = await _resolveOwnerId();
    if (ownerId == null) return;
    final sessionStorage = ref.read(backendSessionStorageProvider);
    final session = await sessionStorage.readSession(ownerId);
    if (session != null) {
      try {
        final client = _createBackendClient(session, sessionStorage);
        await client.logout(session.refreshToken);
      } catch (_) {}
    }
    await sessionStorage.deleteSession(ownerId);
    final db = await ref.read(appDatabaseProvider).database;
    await db.delete(
      'sync_account_links',
      where: 'local_owner_id = ?',
      whereArgs: [ownerId],
    );
    await refreshStatus(ownerIdOverride: ownerId);
  }

  Future<void> loadDevices() async {
    final ownerId = await _resolveOwnerId();
    if (ownerId == null) return;
    final sessionStorage = ref.read(backendSessionStorageProvider);
    final session = await sessionStorage.readSession(ownerId);
    if (session == null) return;
    try {
      final client = _createBackendClient(session, sessionStorage);
      final list = await client.listDevices();
      if (!_disposed && ref.mounted) {
        state = state.copyWith(registeredDevices: list);
      }
    } catch (e) {
      if (!_disposed && ref.mounted) {
        state = state.copyWith(lastError: 'Could not load devices: $e');
      }
    }
  }

  Future<void> revokeRemoteDevice(String targetDeviceId) async {
    final ownerId = await _resolveOwnerId();
    if (ownerId == null) return;
    final sessionStorage = ref.read(backendSessionStorageProvider);
    final session = await sessionStorage.readSession(ownerId);
    if (session == null) return;
    try {
      final client = _createBackendClient(session, sessionStorage);
      await client.revokeDevice(targetDeviceId);
      await loadDevices();
    } catch (e) {
      if (!_disposed && ref.mounted) {
        state = state.copyWith(lastError: 'Could not revoke device: $e');
      }
    }
  }

  void _refreshFinancialProviders() {
    try {
      ref.invalidate(accountProvider);
    } catch (_) {}
    try {
      ref.invalidate(transactionProvider);
    } catch (_) {}
    try {
      ref.invalidate(categoryManagementProvider);
      ref.invalidate(categoriesProvider);
    } catch (_) {}
  }
}

final syncOverviewProvider = NotifierProvider<SyncNotifier, SyncOverviewState>(
  SyncNotifier.new,
);
