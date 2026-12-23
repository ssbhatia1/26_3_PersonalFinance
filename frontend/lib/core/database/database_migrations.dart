import 'package:sqflite/sqflite.dart';

class DatabaseMigrations {
  DatabaseMigrations._();

  static const int currentVersion = 14;

  /// Adds optional ownership/currency references for budget sync preparation.
  /// Existing budget rows deliberately remain unresolved and keep their REAL
  /// amount unchanged until the user confirms ownership and currency.
  static Future<void> applyV14(DatabaseExecutor db) async {
    final columns = await db.rawQuery('PRAGMA table_info(budgets)');
    final existing = columns.map((column) => column['name']).toSet();
    if (!existing.contains('owner_id')) {
      await db.execute('ALTER TABLE budgets ADD COLUMN owner_id TEXT;');
    }
    if (!existing.contains('account_id')) {
      await db.execute('ALTER TABLE budgets ADD COLUMN account_id TEXT;');
    }
    if (!existing.contains('currency_code')) {
      await db.execute('ALTER TABLE budgets ADD COLUMN currency_code TEXT;');
    }
    if (!existing.contains('amount_limit_minor')) {
      await db.execute('ALTER TABLE budgets ADD COLUMN amount_limit_minor INTEGER;');
    }
    if (!existing.contains('sync_status')) {
      await db.execute(
        "ALTER TABLE budgets ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'legacy_unresolved' "
        "CHECK (sync_status IN ('legacy_unresolved', 'local_only', 'sync_ready'));",
      );
    }
  }

  static Future<void> applyV13(DatabaseExecutor db) async {
    final columns = await db.rawQuery('PRAGMA table_info(loan_repayments)');
    if (!columns.any((column) => column['name'] == 'idempotency_key')) {
      await db.execute(
        'ALTER TABLE loan_repayments ADD COLUMN idempotency_key TEXT;',
      );
    }
    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS uq_loan_repayments_idempotency_key
      ON loan_repayments(idempotency_key)
      WHERE idempotency_key IS NOT NULL;
    ''');
  }

  static Future<void> applyV10(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS devices (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        platform TEXT NOT NULL CHECK (platform IN ('android', 'ios', 'windows', 'macos', 'linux', 'web', 'other')),
        display_name TEXT,
        created_at TEXT NOT NULL,
        last_seen_at TEXT,
        revoked_at TEXT,
        UNIQUE (owner_id, id),
        FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_outbox (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        device_id TEXT NOT NULL,
        entity_type TEXT NOT NULL CHECK (
          entity_type IN (
            'account', 'category', 'transaction', 'budget', 'recurring_transaction',
            'payment_record', 'loan', 'loan_repayment', 'financial_goal',
            'investment', 'attachment', 'setting'
          )
        ),
        entity_id TEXT NOT NULL,
        operation TEXT NOT NULL CHECK (operation IN ('create', 'update', 'delete')),
        payload_version INTEGER NOT NULL CHECK (payload_version > 0),
        payload_json TEXT NOT NULL CHECK (length(payload_json) > 0),
        idempotency_key TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending'
          CHECK (status IN ('pending', 'in_flight', 'retry', 'blocked', 'acknowledged')),
        attempt_count INTEGER NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
        next_attempt_at TEXT,
        last_error_code TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        UNIQUE (owner_id, idempotency_key),
        FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
        FOREIGN KEY (owner_id, device_id) REFERENCES devices(owner_id, id) ON DELETE RESTRICT
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_state (
        owner_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        local_revision INTEGER NOT NULL DEFAULT 0 CHECK (local_revision >= 0),
        server_revision INTEGER NOT NULL DEFAULT 0 CHECK (server_revision >= 0),
        last_synced_at TEXT,
        last_mutation_id TEXT,
        PRIMARY KEY (owner_id, entity_type, entity_id),
        FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
        FOREIGN KEY (last_mutation_id) REFERENCES sync_outbox(id) ON DELETE SET NULL
      );
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_devices_owner_active ON devices (owner_id, revoked_at);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_sync_outbox_due ON sync_outbox (status, next_attempt_at, created_at);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_sync_outbox_entity ON sync_outbox (owner_id, entity_type, entity_id);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_sync_state_revision ON sync_state (owner_id, server_revision);',
    );
  }

  static Future<void> applyV11(DatabaseExecutor db) async {
    final columns = await db.rawQuery('PRAGMA table_info(sync_outbox)');
    if (!columns.any((column) => column['name'] == 'base_revision')) {
      await db.execute('''
        ALTER TABLE sync_outbox
        ADD COLUMN base_revision INTEGER NOT NULL DEFAULT 0
          CHECK (base_revision >= 0);
      ''');
    }

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_account_links (
        local_owner_id TEXT PRIMARY KEY,
        remote_owner_id TEXT NOT NULL,
        device_id TEXT NOT NULL,
        last_pulled_revision INTEGER NOT NULL DEFAULT 0
          CHECK (last_pulled_revision >= 0),
        linked_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        UNIQUE (remote_owner_id, device_id),
        FOREIGN KEY (local_owner_id) REFERENCES users(id) ON DELETE RESTRICT,
        FOREIGN KEY (local_owner_id, device_id)
          REFERENCES devices(owner_id, id) ON DELETE RESTRICT
      );
    ''');
  }

  static Future<void> applyV12(DatabaseExecutor db) async {
    final linkColumns = await db.rawQuery(
      'PRAGMA table_info(sync_account_links)',
    );
    if (!linkColumns.any((c) => c['name'] == 'last_synced_at')) {
      await db.execute(
        'ALTER TABLE sync_account_links ADD COLUMN last_synced_at TEXT;',
      );
    }
    if (!linkColumns.any((c) => c['name'] == 'last_sync_error')) {
      await db.execute(
        'ALTER TABLE sync_account_links ADD COLUMN last_sync_error TEXT;',
      );
    }
    if (!linkColumns.any((c) => c['name'] == 'backend_base_url')) {
      await db.execute(
        'ALTER TABLE sync_account_links ADD COLUMN backend_base_url TEXT;',
      );
    }

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_conflicts (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        entity_type TEXT NOT NULL CHECK (
          entity_type IN (
            'account', 'category', 'transaction', 'budget', 'recurring_transaction',
            'payment_record', 'loan', 'loan_repayment', 'financial_goal',
            'investment', 'attachment', 'setting'
          )
        ),
        entity_id TEXT NOT NULL,
        conflict_type TEXT NOT NULL CHECK (
          conflict_type IN (
            'concurrent_update', 'update_vs_delete',
            'delete_vs_update', 'hierarchy_conflict'
          )
        ),
        local_operation TEXT NOT NULL CHECK (
          local_operation IN ('create', 'update', 'delete')
        ),
        remote_operation TEXT NOT NULL CHECK (
          remote_operation IN ('upsert', 'tombstone')
        ),
        local_payload_json TEXT NOT NULL CHECK (length(local_payload_json) > 0),
        remote_payload_json TEXT,
        local_base_revision INTEGER NOT NULL DEFAULT 0 CHECK (local_base_revision >= 0),
        server_revision INTEGER NOT NULL DEFAULT 0 CHECK (server_revision >= 0),
        status TEXT NOT NULL DEFAULT 'open' CHECK (
          status IN ('open', 'resolved_keep_local', 'resolved_keep_remote')
        ),
        resolution_note TEXT,
        created_at TEXT NOT NULL,
        resolved_at TEXT,
        FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
      );
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_sync_conflicts_owner_status ON sync_conflicts (owner_id, status, entity_type, entity_id);',
    );
  }
}
