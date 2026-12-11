import 'package:sqflite/sqflite.dart';

class DatabaseMigrations {
  DatabaseMigrations._();

  static const int currentVersion = 11;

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
}
