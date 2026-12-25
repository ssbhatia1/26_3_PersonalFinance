import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/sync/backend_session_storage.dart';
import '../../../core/sync/backend_sync_client.dart';
import '../../../shared/providers/database_provider.dart';
import '../../authentication/presentation/providers/auth_provider.dart';

class DashboardBackendSessionMissing implements Exception {
  const DashboardBackendSessionMissing();
}

class DashboardIdentityMismatch implements Exception {
  const DashboardIdentityMismatch();
}

class DashboardDateRange {
  final DateTime startDate;
  final DateTime endDate;

  const DashboardDateRange(this.startDate, this.endDate);

  @override
  bool operator ==(Object other) =>
      other is DashboardDateRange &&
      startDate.year == other.startDate.year &&
      startDate.month == other.startDate.month &&
      startDate.day == other.startDate.day &&
      endDate.year == other.endDate.year &&
      endDate.month == other.endDate.month &&
      endDate.day == other.endDate.day;

  @override
  int get hashCode => Object.hash(
        startDate.year,
        startDate.month,
        startDate.day,
        endDate.year,
        endDate.month,
        endDate.day,
      );
}

class DashboardRemoteSnapshot {
  final bool linked;
  final Map<String, dynamic>? data;

  const DashboardRemoteSnapshot({required this.linked, this.data});
}

final dashboardRemoteProvider = FutureProvider.family<DashboardRemoteSnapshot, DashboardDateRange>((ref, range) async {
  final localOwnerId = ref.watch(authProvider.select((state) => state.user?.id));
  if (localOwnerId == null || localOwnerId.isEmpty) {
    return const DashboardRemoteSnapshot(linked: false);
  }

  final db = await ref.read(appDatabaseProvider).database;
  final links = await db.query(
    'sync_account_links',
    where: 'local_owner_id = ?',
    whereArgs: [localOwnerId],
    limit: 1,
  );
  if (links.isEmpty) return const DashboardRemoteSnapshot(linked: false);
  final link = links.single;
  final remoteOwnerId = link['remote_owner_id'] as String?;
  if (remoteOwnerId == null || remoteOwnerId.isEmpty) {
    throw const DashboardIdentityMismatch();
  }

  final storage = ref.read(backendSessionStorageProvider);
  final session = await storage.readSession(localOwnerId);
  if (session == null) throw const DashboardBackendSessionMissing();
  final linkedBaseUrl = link['backend_base_url'] as String?;
  if (session.localOwnerId != localOwnerId ||
      session.remoteOwnerId != remoteOwnerId ||
      (linkedBaseUrl != null && linkedBaseUrl != session.baseUrl)) {
    throw const DashboardIdentityMismatch();
  }

  final client = BackendSyncClient.forSession(
    initialSession: session,
    sessionStorage: storage,
  );
  final profile = await client.getMyProfile();
  if (profile['id'] != remoteOwnerId) throw const DashboardIdentityMismatch();
  final response = await client.dashboardSummary(
    startDate: range.startDate,
    endDate: range.endDate,
  );
  return DashboardRemoteSnapshot(
    linked: true,
    data: Map<String, dynamic>.from(response),
  );
});
