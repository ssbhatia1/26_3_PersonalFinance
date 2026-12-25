import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/sync/backend_sync_client.dart';
import 'package:personal_finance/features/authentication/data/models/user.dart';
import 'package:personal_finance/features/authentication/presentation/providers/auth_provider.dart';
import 'package:personal_finance/features/profile/presentation/screens/profile_settings_screen.dart';
import 'package:personal_finance/features/synchronization/presentation/providers/sync_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'linked password change skips a stale local-current-password check',
    (tester) async {
      final auth = _PasswordAuthNotifier(localPasswordValid: false);
      final sync = _PasswordSyncNotifier(linked: true);
      await _pumpProfile(tester, auth, sync);
      await _enterValidPasswordForm(tester);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Update Password'));
      await tester.pumpAndSettle();

      expect(sync.passwordCalls, 1);
      expect(auth.verifyCalls, 0);
      expect(auth.backendConfirmedCalls, 1);
      expect(auth.localChangeCalls, 0);
    },
  );

  testWidgets(
    'local-only password change still verifies local current password',
    (tester) async {
      final auth = _PasswordAuthNotifier(localPasswordValid: true);
      final sync = _PasswordSyncNotifier(linked: false);
      await _pumpProfile(tester, auth, sync);
      await _enterValidPasswordForm(tester);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Update Password'));
      await tester.pumpAndSettle();

      expect(sync.passwordCalls, 1);
      expect(auth.verifyCalls, 1);
      expect(auth.localChangeCalls, 1);
      expect(auth.backendConfirmedCalls, 0);
    },
  );

  testWidgets('backend password rejection does not change the local hash', (
    tester,
  ) async {
    final auth = _PasswordAuthNotifier(localPasswordValid: false);
    final sync = _PasswordSyncNotifier(
      linked: true,
      failure: SyncHttpException(
        422,
        Uri(scheme: 'https', host: 'backend.example.test'),
      ),
    );
    await _pumpProfile(tester, auth, sync);
    await _enterValidPasswordForm(tester);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Update Password'));
    await tester.pumpAndSettle();

    expect(sync.passwordCalls, 1);
    expect(auth.verifyCalls, 0);
    expect(auth.backendConfirmedCalls, 0);
    expect(auth.localChangeCalls, 0);
  });
}

Future<void> _pumpProfile(
  WidgetTester tester,
  _PasswordAuthNotifier auth,
  _PasswordSyncNotifier sync,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith(() => auth),
        syncOverviewProvider.overrideWith(() => sync),
      ],
      child: const MaterialApp(home: ProfileSettingsScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _enterValidPasswordForm(WidgetTester tester) async {
  Future<void> enter(int index, String value) async {
    final field = find.byType(TextFormField).at(index);
    await tester.ensureVisible(field);
    await tester.enterText(field, value);
  }

  await enter(3, 'stale-local-password-123');
  await enter(4, 'new-backend-password-456');
  await enter(5, 'new-backend-password-456');
  tester.binding.focusManager.primaryFocus?.unfocus();
  final button = find.widgetWithText(OutlinedButton, 'Update Password');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
}

class _PasswordAuthNotifier extends AuthNotifier {
  _PasswordAuthNotifier({required this.localPasswordValid});
  final bool localPasswordValid;
  int verifyCalls = 0;
  int localChangeCalls = 0;
  int backendConfirmedCalls = 0;

  @override
  AuthState build() => AuthState(user: _profileUser, isInitializing: false);

  @override
  Future<bool> verifyCurrentPassword(String password) async {
    verifyCalls++;
    return localPasswordValid;
  }

  @override
  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    localChangeCalls++;
    return true;
  }

  @override
  Future<bool> storePasswordAfterBackendConfirmation(String newPassword) async {
    backendConfirmedCalls++;
    return true;
  }

  @override
  Future<bool> updateProfile({
    required String fullName,
    required String email,
    required String username,
  }) async => true;
}

class _PasswordSyncNotifier extends SyncNotifier {
  _PasswordSyncNotifier({required this.linked, this.failure});
  final bool linked;
  final Object? failure;
  int passwordCalls = 0;

  @override
  SyncOverviewState build() => const SyncOverviewState();

  @override
  Future<Map<String, dynamic>?> loadLinkedProfile(String localOwnerId) async =>
      null;

  @override
  Future<bool> changeLinkedPassword({
    required String localOwnerId,
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    passwordCalls++;
    if (failure != null) throw failure!;
    return linked;
  }
}

final _profileUser = User(
  id: 'local-profile-user',
  email: 'profile@example.test',
  username: 'profile_user',
  fullName: 'Profile User',
  passwordHash: 'test-hash',
  salt: 'test-salt',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);
