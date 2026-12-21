import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/sync/backend_sync_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('dashboard endpoint uses authenticated API path and inclusive date filters', () {
    final uri = BackendSyncClient.dashboardSummaryUri(
      baseUri: Uri.parse('https://finance.example.test/api/'),
      startDate: DateTime(2026, 12, 1, 23, 59),
      endDate: DateTime(2026, 12, 17),
    );

    expect(uri.path, '/api/v1/dashboard');
    expect(uri.queryParameters, {
      'startDate': '2026-12-01',
      'endDate': '2026-12-17',
    });
  });
}
