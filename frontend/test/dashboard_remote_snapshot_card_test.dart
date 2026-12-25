import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/sync/backend_sync_client.dart';
import 'package:personal_finance/features/dashboard/data/dashboard_remote_provider.dart';
import 'package:personal_finance/features/dashboard/presentation/widgets/dashboard_remote_snapshot_card.dart';

void main() {
  final range = DashboardDateRange(DateTime(2026, 12, 1), DateTime(2026, 12, 31));

  Future<void> pump(WidgetTester tester, AsyncValue<DashboardRemoteSnapshot> state) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [dashboardRemoteProvider(range).overrideWith((ref) async => state.requireValue)],
      child: MaterialApp(home: Scaffold(body: DashboardRemoteSnapshotCard(dateRange: range))),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('verified linked snapshot hides unlinked warning', (tester) async {
    await pump(tester, const AsyncData(DashboardRemoteSnapshot(linked: true, data: {})));
    expect(find.text('Connected backend snapshot'), findsOneWidget);
    expect(find.textContaining('No backend account is linked'), findsNothing);
  });

  testWidgets('genuinely unlinked state explains local data remains available', (tester) async {
    await pump(tester, const AsyncData(DashboardRemoteSnapshot(linked: false)));
    expect(find.textContaining('No backend account is linked'), findsOneWidget);
    expect(find.textContaining('local SQLite dashboard remains available'), findsOneWidget);
  });

  testWidgets('temporary backend failure does not claim account is unlinked', (tester) async {
    final error = AsyncError<DashboardRemoteSnapshot>(
      SyncHttpException(503, Uri.parse('https://backend.example.test/api/v1/dashboard')),
      StackTrace.current,
    );
    await pump(tester, error);
    expect(find.textContaining('Backend unavailable'), findsOneWidget);
    expect(find.textContaining('No backend account is linked'), findsNothing);
  });
}
