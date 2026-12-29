import 'package:sqflite/sqflite.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_migrations.dart';
import '../../../../core/database/database_tables.dart';
import '../models/support_request.dart';

/// Builds strictly sanitized local database and sync integrity diagnostics.
/// Never reads or emits passwords, password salts/hashes, JWTs, refresh tokens,
/// session tokens, emails, account numbers, or raw transaction notes.
class SupportDiagnosticsService {
  static const String localHelpdeskNotice =
      'Local-first diagnostics only. No live remote helpdesk, SLA queue, or '
      'external ticket agent is connected, and no data is transmitted automatically.';

  final AppDatabase _dbManager;

  SupportDiagnosticsService([AppDatabase? dbManager])
    : _dbManager = dbManager ?? AppDatabase.instance;

  Future<SanitizedDiagnosticReport> generateReport(String ownerId) async {
    final db = await _dbManager.database;

    final integrityRows = await db.rawQuery('PRAGMA integrity_check');
    final integrityResult = integrityRows.isNotEmpty
        ? (integrityRows.first.values.first?.toString() ?? 'unknown')
        : 'unknown';

    final fkRows = await db.rawQuery('PRAGMA foreign_key_check');

    final accountCount = Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM ${DatabaseTables.accounts} '
            'WHERE user_id = ? AND is_deleted = 0',
            [ownerId],
          ),
        ) ??
        0;

    final txCount = Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM ${DatabaseTables.transactions} t '
            'INNER JOIN ${DatabaseTables.accounts} a '
            'ON a.id = t.source_account_id AND a.user_id = ? AND a.is_deleted = 0 '
            'WHERE t.is_deleted = 0',
            [ownerId],
          ),
        ) ??
        0;

    final loanCount = Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM ${DatabaseTables.loans} l '
            'INNER JOIN ${DatabaseTables.accounts} a '
            'ON a.id = l.account_id AND a.user_id = ? AND a.is_deleted = 0',
            [ownerId],
          ),
        ) ??
        0;

    final pendingOutbox = await _countIfTableExists(
      db,
      'sync_outbox',
      "owner_id = ? AND status IN ('pending', 'retry', 'in_flight')",
      [ownerId],
    );
    final blockedOutbox = await _countIfTableExists(
      db,
      'sync_outbox',
      "owner_id = ? AND status = 'blocked'",
      [ownerId],
    );
    final openConflicts = await _countIfTableExists(
      db,
      'sync_conflicts',
      "owner_id = ? AND status = 'open'",
      [ownerId],
    );

    return SanitizedDiagnosticReport(
      generatedAtUtc: DateTime.now().toUtc(),
      schemaVersion: DatabaseMigrations.currentVersion,
      sqliteIntegrityResult: integrityResult,
      foreignKeyViolationCount: fkRows.length,
      activeAccountCount: accountCount,
      activeTransactionCount: txCount,
      activeLoanCount: loanCount,
      syncOutboxPendingCount: pendingOutbox,
      syncOutboxBlockedCount: blockedOutbox,
      openConflictCount: openConflicts,
      redactionGuarantees: const {
        'passwordsExcluded': true,
        'passwordHashesAndSaltsExcluded': true,
        'sessionAndRefreshTokensExcluded': true,
        'emailsAndCredentialsExcluded': true,
        'rawFinancialNotesExcluded': true,
      },
      notice: localHelpdeskNotice,
    );
  }

  Future<int> _countIfTableExists(
    Database db,
    String table,
    String where,
    List<Object?> args,
  ) async {
    final exists = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      [table],
    );
    if (exists.isEmpty) return 0;
    return Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM $table WHERE $where',
            args,
          ),
        ) ??
        0;
  }
}
