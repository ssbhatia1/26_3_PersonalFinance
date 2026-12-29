import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../models/support_request.dart';
import '../services/support_diagnostics_service.dart';

class SupportRepository {
  final AppDatabase _dbManager;
  final SupportDiagnosticsService _diagnosticsService;
  final _uuid = const Uuid();

  SupportRepository([
    AppDatabase? dbManager,
    SupportDiagnosticsService? diagnosticsService,
  ]) : _dbManager = dbManager ?? AppDatabase.instance,
       _diagnosticsService =
           diagnosticsService ?? SupportDiagnosticsService(dbManager);

  Future<List<SupportRequestRecord>> listRequests(String ownerId) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.supportRequests,
      where: 'owner_id = ?',
      whereArgs: [ownerId],
      orderBy: 'created_at DESC',
    );
    return rows.map(SupportRequestRecord.fromMap).toList();
  }

  Future<SupportRequestRecord> createRequest({
    required String ownerId,
    required String subject,
    required String category,
    required String description,
    bool includeSanitizedDiagnostics = true,
  }) async {
    final cleanSubject = subject.trim();
    final cleanDescription = description.trim();
    if (cleanSubject.isEmpty || cleanSubject.length > 160) {
      throw ArgumentError('Subject must be between 1 and 160 characters.');
    }
    if (!SupportCategories.all.contains(category)) {
      throw ArgumentError('Invalid support category: $category');
    }
    if (cleanDescription.isEmpty || cleanDescription.length > 5000) {
      throw ArgumentError('Description must be between 1 and 5000 characters.');
    }

    String? snapshotJson;
    if (includeSanitizedDiagnostics) {
      final report = await _diagnosticsService.generateReport(ownerId);
      snapshotJson = const JsonEncoder.withIndent('  ').convert(report.toJson());
    }

    final db = await _dbManager.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final id = _uuid.v4();
    await db.insert(DatabaseTables.supportRequests, {
      'id': id,
      'owner_id': ownerId,
      'subject': cleanSubject,
      'category': category,
      'description': cleanDescription,
      'status': SupportStatuses.localDraft,
      'include_sanitized_diagnostics': includeSanitizedDiagnostics ? 1 : 0,
      'diagnostic_snapshot_json': snapshotJson,
      'created_at': now,
      'updated_at': now,
    });

    final rows = await db.query(
      DatabaseTables.supportRequests,
      where: 'id = ? AND owner_id = ?',
      whereArgs: [id, ownerId],
      limit: 1,
    );
    return SupportRequestRecord.fromMap(rows.first);
  }

  Future<void> updateStatus({
    required String ownerId,
    required String requestId,
    required String status,
  }) async {
    if (!SupportStatuses.all.contains(status)) {
      throw ArgumentError('Invalid support request status: $status');
    }
    final db = await _dbManager.database;
    await db.update(
      DatabaseTables.supportRequests,
      {
        'status': status,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ? AND owner_id = ?',
      whereArgs: [requestId, ownerId],
    );
  }

  Future<void> deleteRequest({
    required String ownerId,
    required String requestId,
  }) async {
    final db = await _dbManager.database;
    await db.delete(
      DatabaseTables.supportRequests,
      where: 'id = ? AND owner_id = ?',
      whereArgs: [requestId, ownerId],
    );
  }

  Future<SanitizedDiagnosticReport> generateDiagnostics(String ownerId) =>
      _diagnosticsService.generateReport(ownerId);

  Future<String> exportRequestPackage({
    required String ownerId,
    required String requestId,
  }) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.supportRequests,
      where: 'id = ? AND owner_id = ?',
      whereArgs: [requestId, ownerId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('Support request not found for this user.');
    }
    final record = SupportRequestRecord.fromMap(rows.first);
    final payload = {
      'id': record.id,
      'subject': record.subject,
      'category': record.category,
      'description': record.description,
      'status': SupportStatuses.exportedForSupport,
      'createdAt': record.createdAt.toIso8601String(),
      'diagnostics': record.diagnosticSnapshotJson != null
          ? jsonDecode(record.diagnosticSnapshotJson!)
          : null,
      'notice': SupportDiagnosticsService.localHelpdeskNotice,
    };
    await updateStatus(
      ownerId: ownerId,
      requestId: requestId,
      status: SupportStatuses.exportedForSupport,
    );
    return const JsonEncoder.withIndent('  ').convert(payload);
  }
}
