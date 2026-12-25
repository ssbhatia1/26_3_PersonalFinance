import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/sync/backend_session_storage.dart';
import 'package:personal_finance/core/sync/backend_sync_client.dart';
import 'package:personal_finance/features/authentication/data/models/user.dart';
import 'package:personal_finance/features/authentication/presentation/providers/auth_provider.dart';
import 'package:personal_finance/features/synchronization/presentation/providers/sync_provider.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';
import 'package:sqflite/sqflite.dart';

const _localOwner = 'usr_demo_primary';
const _remoteOwner = 'remote-profile-owner';
const _deviceId = 'profile-test-device';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase dbManager;
  late Database db;
  late InMemoryBackendSessionStorage sessions;
  late _ProfileBackendClient backend;
  late ProviderContainer container;

  setUp(() async {
    dbManager = AppDatabase.inMemory();
    db = await dbManager.database;
    await db.insert('devices', {
      'id': _deviceId,
      'owner_id': _localOwner,
      'platform': 'windows',
      'created_at': DateTime.utc(2026).toIso8601String(),
    });
    sessions = InMemoryBackendSessionStorage();
    await sessions.writeSession(_session());
    await _insertLink(db);
    backend = _ProfileBackendClient();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(dbManager),
        backendSessionStorageProvider.overrideWithValue(sessions),
        authProvider.overrideWith(_TestAuthNotifier.new),
        syncBackendClientFactoryProvider.overrideWithValue(
          (session, storage) => backend,
        ),
      ],
    );
    addTearDown(() async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      container.dispose();
      await dbManager.close();
    });
  });

  test(
    'correct mapping loads and updates only the mapped backend profile',
    () async {
      final notifier = container.read(syncOverviewProvider.notifier);
      final loaded = await notifier.loadLinkedProfile(_localOwner);
      expect(loaded?['id'], _remoteOwner);

      await notifier.updateLinkedProfile(
        localOwnerId: _localOwner,
        fullName: 'Updated Name',
        email: 'updated@example.test',
        username: 'updated_user',
      );

      expect(backend.calls.where((c) => c == 'GET profile'), hasLength(2));
      expect(backend.updates, [
        {
          'fullName': 'Updated Name',
          'email': 'updated@example.test',
          'username': 'updated_user',
        },
      ]);
    },
  );

  test(
    'missing mapping stays local-only when no backend session exists',
    () async {
      await db.delete('sync_account_links');
      await sessions.deleteSession(_localOwner);
      final notifier = container.read(syncOverviewProvider.notifier);

      expect(await notifier.loadLinkedProfile(_localOwner), isNull);
      await notifier.updateLinkedProfile(
        localOwnerId: _localOwner,
        fullName: 'Local Name',
        email: 'local@example.test',
        username: 'local_user',
      );
      expect(backend.calls, isEmpty);
    },
  );

  test(
    'orphaned session without mapping is rejected before profile access',
    () async {
      await db.delete('sync_account_links');
      final notifier = container.read(syncOverviewProvider.notifier);

      await expectLater(
        notifier.loadLinkedProfile(_localOwner),
        throwsA(isA<StateError>()),
      );
      expect(backend.calls, isEmpty);
    },
  );

  test('wrong returned backend ID prevents profile mutation', () async {
    backend.profileId = 'different-backend-user';
    final notifier = container.read(syncOverviewProvider.notifier);

    await expectLater(
      notifier.updateLinkedProfile(
        localOwnerId: _localOwner,
        fullName: 'Must Not Update',
        email: 'other@example.test',
        username: 'other_user',
      ),
      throwsA(isA<StateError>()),
    );
    expect(backend.updates, isEmpty);
  });

  test(
    'stale mapping and different logged-in backend identity are rejected',
    () async {
      await sessions.writeSession(_session(remoteOwnerId: 'stale-owner'));
      final notifier = container.read(syncOverviewProvider.notifier);

      await expectLater(
        notifier.loadLinkedProfile(_localOwner),
        throwsA(isA<StateError>()),
      );
      expect(backend.calls, isEmpty);
    },
  );

  test(
    'duplicate local mapping is rejected by the SQLite primary key',
    () async {
      await db.insert('devices', {
        'id': 'profile-test-device-2',
        'owner_id': _localOwner,
        'platform': 'windows',
        'created_at': DateTime.utc(2026).toIso8601String(),
      });

      await expectLater(
        _insertLink(db, deviceId: 'profile-test-device-2'),
        throwsA(isA<DatabaseException>()),
      );
      expect(await db.query('sync_account_links'), hasLength(1));
    },
  );

  test(
    'profile retries coalesce and run before financial pull without duplicates',
    () async {
      backend.profilePutStatus = 503;
      final notifier = container.read(syncOverviewProvider.notifier);

      await _update(notifier, 'First Name', 'first@example.test', 'first_user');
      await _update(
        notifier,
        'Latest Name',
        'latest@example.test',
        'latest_user',
      );
      final key = 'pending_profile_update_$_localOwner';
      final queuedRows = await db.query(
        'settings',
        where: 'key = ?',
        whereArgs: [key],
      );
      expect(queuedRows, hasLength(1));
      final payload = jsonDecode(queuedRows.single['value'] as String) as Map;
      expect(payload, {
        'fullName': 'Latest Name',
        'email': 'latest@example.test',
        'username': 'latest_user',
      });
      expect(payload.keys, isNot(contains('password')));
      expect(payload.keys, isNot(contains('accessToken')));
      expect(payload.keys, isNot(contains('refreshToken')));

      backend.profilePutStatus = 200;
      await notifier.synchronizeNow();
      final successfulPuts = backend.calls
          .where((c) => c == 'PUT profile')
          .toList();
      expect(successfulPuts, hasLength(3));
      expect(backend.updates.last['fullName'], 'Latest Name');
      expect(
        backend.calls.indexOf('PUT profile:Latest Name'),
        lessThan(backend.calls.indexOf('GET pull')),
      );
      expect(
        await db.query('settings', where: 'key = ?', whereArgs: [key]),
        isEmpty,
      );

      await notifier.synchronizeNow();
      expect(backend.calls.where((c) => c == 'PUT profile'), hasLength(3));
    },
  );

  test(
    'offline profile update is queued and applied after connectivity returns',
    () async {
      backend.offline = true;
      final notifier = container.read(syncOverviewProvider.notifier);
      await _update(
        notifier,
        'Offline Name',
        'offline@example.test',
        'offline_user',
      );
      final key = 'pending_profile_update_$_localOwner';
      expect(
        await db.query('settings', where: 'key = ?', whereArgs: [key]),
        hasLength(1),
      );
      expect(backend.updates, isEmpty);

      backend.offline = false;
      await notifier.synchronizeNow();

      expect(backend.updates, hasLength(1));
      expect(backend.updates.single['fullName'], 'Offline Name');
      expect(
        await db.query('settings', where: 'key = ?', whereArgs: [key]),
        isEmpty,
      );
    },
  );

  test(
    'authentication expiry during retry preserves the queue for recovery',
    () async {
      backend.profilePutStatus = 503;
      final notifier = container.read(syncOverviewProvider.notifier);
      await _update(
        notifier,
        'Queued Name',
        'queued@example.test',
        'queued_user',
      );
      final key = 'pending_profile_update_$_localOwner';

      backend.profileGetStatus = 401;
      expect(await notifier.synchronizeNow(), isNull);
      expect(
        await db.query('settings', where: 'key = ?', whereArgs: [key]),
        hasLength(1),
      );
      expect(backend.calls, contains('POST refresh'));

      backend.profileGetStatus = 200;
      backend.profilePutStatus = 200;
      await notifier.synchronizeNow();
      expect(
        await db.query('settings', where: 'key = ?', whereArgs: [key]),
        isEmpty,
      );
    },
  );

  test(
    'backend password rejection leaves password state and retry queue untouched',
    () async {
      backend.passwordStatus = 422;
      final notifier = container.read(syncOverviewProvider.notifier);
      await expectLater(
        notifier.changeLinkedPassword(
          localOwnerId: _localOwner,
          currentPassword: 'incorrect-current-password',
          newPassword: 'new-backend-password-456',
          confirmPassword: 'new-backend-password-456',
        ),
        throwsA(isA<SyncHttpException>()),
      );
      expect(backend.passwordChanges, hasLength(1));
      expect(await db.query('settings'), isEmpty);
    },
  );

  test(
    'successful linked password request is online-only and is never queued',
    () async {
      final notifier = container.read(syncOverviewProvider.notifier);
      expect(
        await notifier.changeLinkedPassword(
          localOwnerId: _localOwner,
          currentPassword: 'backend-current-password',
          newPassword: 'new-backend-password-456',
          confirmPassword: 'new-backend-password-456',
        ),
        isTrue,
      );
      expect(backend.passwordChanges, hasLength(1));
      expect(await db.query('settings'), isEmpty);
    },
  );
}

Future<void> _update(
  SyncNotifier notifier,
  String fullName,
  String email,
  String username,
) => notifier.updateLinkedProfile(
  localOwnerId: _localOwner,
  fullName: fullName,
  email: email,
  username: username,
);

BackendSyncSession _session({String remoteOwnerId = _remoteOwner}) =>
    BackendSyncSession(
      localOwnerId: _localOwner,
      remoteOwnerId: remoteOwnerId,
      remoteEmail: 'profile@example.test',
      remoteFullName: 'Profile User',
      deviceId: _deviceId,
      baseUrl: 'https://backend.example.test',
      accessToken: 'test-access-token',
      refreshToken: 'test-refresh-token',
    );

Future<void> _insertLink(Database db, {String deviceId = _deviceId}) async {
  await db.insert('sync_account_links', {
    'local_owner_id': _localOwner,
    'remote_owner_id': _remoteOwner,
    'device_id': deviceId,
    'last_pulled_revision': 0,
    'linked_at': DateTime.utc(2026).toIso8601String(),
    'updated_at': DateTime.utc(2026).toIso8601String(),
    'backend_base_url': 'https://backend.example.test',
  });
}

class _TestAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => AuthState(user: _testUser, isInitializing: false);
}

final _testUser = User(
  id: _localOwner,
  email: 'profile@example.test',
  username: 'profile_user',
  fullName: 'Profile User',
  passwordHash: 'test-hash',
  salt: 'test-salt',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

class _ProfileBackendClient extends BackendSyncClient {
  _ProfileBackendClient()
    : super(
        baseUri: Uri.parse('https://backend.example.test'),
        accessToken: () => 'test-access-token',
        deviceId: _deviceId,
      );

  final calls = <String>[];
  final updates = <Map<String, dynamic>>[];
  final passwordChanges = <Map<String, String>>[];
  String profileId = _remoteOwner;
  int profileGetStatus = 200;
  int profilePutStatus = 200;
  int passwordStatus = 200;
  bool offline = false;

  @override
  Future<Map<String, dynamic>> getMyProfile() async {
    calls.add('GET profile');
    if (profileGetStatus != 200) {
      if (profileGetStatus == 401) calls.add('POST refresh');
      throw SyncHttpException(
        profileGetStatus,
        Uri.parse('https://backend.example.test/api/v1/users/me'),
      );
    }
    return {
      'id': profileId,
      'email': 'profile@example.test',
      'fullName': 'Profile User',
      'username': 'profile_user',
    };
  }

  @override
  Future<Map<String, dynamic>> updateMyProfile({
    required String fullName,
    required String email,
    required String username,
  }) async {
    calls.add('PUT profile');
    if (offline) throw const SocketException('offline in test');
    if (profilePutStatus != 200) {
      throw SyncHttpException(
        profilePutStatus,
        Uri.parse('https://backend.example.test/api/v1/users/me'),
      );
    }
    final payload = {
      'fullName': fullName,
      'email': email,
      'username': username,
    };
    updates.add(payload);
    calls.add('PUT profile:$fullName');
    return payload;
  }

  @override
  Future<void> changeMyPassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    calls.add('POST password');
    passwordChanges.add({
      'currentPassword': currentPassword,
      'newPassword': newPassword,
      'confirmPassword': confirmPassword,
    });
    if (passwordStatus != 200) {
      throw SyncHttpException(
        passwordStatus,
        Uri.parse('https://backend.example.test/api/v1/users/me/password'),
      );
    }
  }

  @override
  Future<Map<String, dynamic>> pull({
    required int cursor,
    int limit = 100,
  }) async {
    calls.add('GET pull');
    return {'changes': [], 'nextCursor': cursor, 'hasMore': false};
  }

  @override
  Future<List<Map<String, dynamic>>> push(
    List<Map<String, dynamic>> operations,
  ) async => const [];
}
