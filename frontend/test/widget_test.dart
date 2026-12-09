import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/main.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';
import 'package:personal_finance/features/authentication/data/session_token_storage.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(AppDatabase.inMemory()),
          sessionTokenStorageProvider.overrideWithValue(
            _TestSessionTokenStorage(),
          ),
        ],
        child: const PersonalFinanceApp(),
      ),
    );
    expect(find.byType(PersonalFinanceApp), findsOneWidget);
  });
}

class _TestSessionTokenStorage implements SessionTokenStorage {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String token) async {}

  @override
  Future<void> delete() async {}
}
