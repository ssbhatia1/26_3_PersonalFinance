import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/sync/backend_session_storage.dart';
import 'package:personal_finance/features/authentication/data/models/user.dart';
import 'package:personal_finance/features/authentication/presentation/providers/auth_provider.dart';
import 'package:personal_finance/features/support_services/data/repositories/remote_helpdesk_repository.dart';
import 'package:personal_finance/features/support_services/presentation/screens/helpdesk_portal_screen.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';

void main() {
  testWidgets(
    'remote portal clearly reports unlinked state without queueing tickets',
    (tester) async {
      late AppDatabase database;
      await tester.runAsync(() async {
        database = AppDatabase.inMemory();
        await database.database;
      });

      final now = DateTime.utc(2026, 12, 29);
      final user = User(
        id: 'local-owner',
        email: 'owner@example.test',
        username: 'owner',
        fullName: 'Owner',
        passwordHash: 'hash',
        salt: 'salt',
        createdAt: now,
        updatedAt: now,
      );
      final remoteRepository = RemoteHelpdeskRepository(
        database: database,
        sessionStorage: InMemoryBackendSessionStorage(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            remoteHelpdeskRepositoryProvider.overrideWithValue(
              remoteRepository,
            ),
            authProvider.overrideWith(() => _FixedAuthNotifier(user)),
          ],
          child: const MaterialApp(home: HelpdeskPortalScreen()),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump();

      expect(find.text('Live helpdesk is not connected'), findsOneWidget);
      expect(
        find.textContaining(
          'Remote tickets are not queued while offline or unlinked',
        ),
        findsOneWidget,
      );

      await tester.runAsync(() => database.close());
    },
  );
}

class _FixedAuthNotifier extends AuthNotifier {
  _FixedAuthNotifier(this._user);

  final User _user;

  @override
  AuthState build() => AuthState(user: _user);
}
