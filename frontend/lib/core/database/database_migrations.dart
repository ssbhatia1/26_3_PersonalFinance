import 'package:sqflite/sqflite.dart';

class DatabaseMigrations {
  DatabaseMigrations._();

  static const int currentVersion = 16;

  static Future<void> applyV16(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tax_category_tags (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        category_id TEXT NOT NULL,
        tax_classification TEXT NOT NULL CHECK (
          tax_classification IN (
            'taxable_income', 'exempt_income', 'deductible_expense',
            'tax_paid', 'non_taxable'
          )
        ),
        section_label TEXT,
        notes TEXT,
        updated_at TEXT NOT NULL,
        UNIQUE (owner_id, category_id),
        FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE,
        FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE CASCADE
      );
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_tax_category_tags_owner
      ON tax_category_tags(owner_id, tax_classification);
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS households (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 120),
        created_by_user_id TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (created_by_user_id) REFERENCES users(id) ON DELETE RESTRICT
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS household_members (
        id TEXT PRIMARY KEY,
        household_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        role TEXT NOT NULL CHECK (role IN ('owner', 'admin', 'contributor', 'viewer')),
        status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('invited', 'active', 'revoked')),
        invited_by_user_id TEXT,
        invited_email TEXT,
        joined_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        UNIQUE (household_id, user_id),
        FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE,
        FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
        FOREIGN KEY (invited_by_user_id) REFERENCES users(id) ON DELETE SET NULL
      );
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_household_members_user
      ON household_members(user_id, status);
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS household_account_shares (
        id TEXT PRIMARY KEY,
        household_id TEXT NOT NULL,
        account_id TEXT NOT NULL,
        owner_user_id TEXT NOT NULL,
        permission TEXT NOT NULL DEFAULT 'view' CHECK (permission IN ('view', 'transact', 'manage')),
        shared_at TEXT NOT NULL,
        revoked_at TEXT,
        UNIQUE (household_id, account_id),
        FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE,
        FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE,
        FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE
      );
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_household_account_shares_active
      ON household_account_shares(household_id, revoked_at);
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS automation_rules (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        name TEXT NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 120),
        trigger_type TEXT NOT NULL CHECK (
          trigger_type IN ('transaction_created', 'budget_threshold', 'bill_due')
        ),
        condition_json TEXT NOT NULL CHECK (length(condition_json) > 0),
        action_type TEXT NOT NULL CHECK (
          action_type IN ('assign_category', 'create_notification', 'append_note')
        ),
        action_json TEXT NOT NULL CHECK (length(action_json) > 0),
        priority INTEGER NOT NULL DEFAULT 100,
        is_enabled INTEGER NOT NULL DEFAULT 1 CHECK (is_enabled IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE
      );
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_automation_rules_owner_priority
      ON automation_rules(owner_id, is_enabled, priority, created_at);
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS automation_rule_executions (
        id TEXT PRIMARY KEY,
        rule_id TEXT NOT NULL,
        owner_id TEXT NOT NULL,
        target_entity_type TEXT NOT NULL,
        target_entity_id TEXT NOT NULL,
        dedup_key TEXT NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('succeeded', 'failed', 'skipped')),
        summary TEXT NOT NULL,
        error_message TEXT,
        executed_at TEXT NOT NULL,
        UNIQUE (owner_id, rule_id, dedup_key),
        FOREIGN KEY (rule_id) REFERENCES automation_rules(id) ON DELETE CASCADE,
        FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE
      );
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_automation_executions_owner_time
      ON automation_rule_executions(owner_id, executed_at DESC);
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS local_notifications (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        source_event_id TEXT NOT NULL,
        title TEXT NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 200),
        body TEXT NOT NULL CHECK (length(body) <= 1000),
        category TEXT NOT NULL DEFAULT 'automation',
        is_read INTEGER NOT NULL DEFAULT 0 CHECK (is_read IN (0, 1)),
        created_at TEXT NOT NULL,
        UNIQUE (owner_id, source_event_id),
        FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE
      );
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_local_notifications_owner_created
      ON local_notifications(owner_id, created_at DESC);
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS support_requests (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        subject TEXT NOT NULL CHECK (length(trim(subject)) BETWEEN 1 AND 160),
        category TEXT NOT NULL CHECK (
          category IN ('bug_report', 'data_recovery', 'billing_inquiry', 'feature_feedback', 'other')
        ),
        description TEXT NOT NULL CHECK (length(trim(description)) BETWEEN 1 AND 5000),
        status TEXT NOT NULL DEFAULT 'local_draft' CHECK (
          status IN ('local_draft', 'ready_to_export', 'exported_for_support')
        ),
        include_sanitized_diagnostics INTEGER NOT NULL DEFAULT 1 CHECK (include_sanitized_diagnostics IN (0, 1)),
        diagnostic_snapshot_json TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE
      );
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_support_requests_owner_created
      ON support_requests(owner_id, created_at DESC);
    ''');
  }

  static Future<void> applyV15(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS financial_notes (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        title TEXT NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 160),
        content TEXT NOT NULL CHECK (length(content) <= 100000),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE
      );
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_financial_notes_owner_updated
      ON financial_notes(owner_id, updated_at DESC);
    ''');
    final attachmentColumns = await db.rawQuery(
      'PRAGMA table_info(attachments)',
    );
    if (!attachmentColumns.any((column) => column['name'] == 'file_data')) {
      await db.execute('ALTER TABLE attachments ADD COLUMN file_data BLOB;');
    }
  }

  /// Adds optional ownership/currency references for budget sync preparation.
  /// Existing budget rows deliberately remain unresolved and keep their REAL
  /// amount unchanged until the user confirms ownership and currency.
  static Future<void> applyV14(DatabaseExecutor db) async {
    final budgetTables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='budgets'",
    );
    if (budgetTables.isEmpty) {
      return;
    }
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
      await db.execute(
        'ALTER TABLE budgets ADD COLUMN amount_limit_minor INTEGER;',
      );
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
