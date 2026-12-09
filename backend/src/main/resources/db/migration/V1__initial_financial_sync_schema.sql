CREATE TABLE users (
    id VARCHAR(128) PRIMARY KEY,
    external_subject VARCHAR(255) UNIQUE,
    email VARCHAR(320) NOT NULL,
    full_name VARCHAR(200) NOT NULL,
    status VARCHAR(16) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'disabled', 'deletion_pending')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ
);

CREATE UNIQUE INDEX uq_users_email_normalized ON users (lower(email));

CREATE TABLE devices (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    platform VARCHAR(16) NOT NULL
        CHECK (platform IN ('android', 'ios', 'windows', 'macos', 'linux', 'web', 'other')),
    display_name VARCHAR(120),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    last_seen_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ,
    last_pulled_revision BIGINT NOT NULL DEFAULT 0 CHECK (last_pulled_revision >= 0),
    CONSTRAINT uq_devices_owner_id UNIQUE (owner_id, id),
    CONSTRAINT fk_devices_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
);

CREATE TABLE categories (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    name VARCHAR(120) NOT NULL,
    type VARCHAR(16) NOT NULL CHECK (type IN ('income', 'expense', 'transfer')),
    icon VARCHAR(80) NOT NULL,
    color VARCHAR(16) NOT NULL,
    parent_id VARCHAR(128),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    server_revision BIGINT NOT NULL DEFAULT 0 CHECK (server_revision >= 0),
    CONSTRAINT uq_categories_owner_id UNIQUE (owner_id, id),
    CONSTRAINT uq_categories_owner_name_type UNIQUE (owner_id, name, type),
    CONSTRAINT fk_categories_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_categories_parent FOREIGN KEY (owner_id, parent_id)
        REFERENCES categories(owner_id, id) ON DELETE RESTRICT
);

CREATE TABLE accounts (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    name VARCHAR(160) NOT NULL,
    type VARCHAR(48) NOT NULL,
    institution VARCHAR(160),
    masked_reference VARCHAR(80),
    opening_balance_minor BIGINT NOT NULL DEFAULT 0,
    current_balance_minor BIGINT NOT NULL DEFAULT 0,
    currency_code CHAR(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    status VARCHAR(16) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'closed', 'frozen')),
    credit_limit_minor BIGINT NOT NULL DEFAULT 0 CHECK (credit_limit_minor >= 0),
    interest_rate NUMERIC(9, 6) NOT NULL DEFAULT 0 CHECK (interest_rate >= 0),
    opened_at DATE,
    notes TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    server_revision BIGINT NOT NULL DEFAULT 0 CHECK (server_revision >= 0),
    CONSTRAINT uq_accounts_owner_id UNIQUE (owner_id, id),
    CONSTRAINT uq_accounts_owner_id_currency UNIQUE (owner_id, id, currency_code),
    CONSTRAINT fk_accounts_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
);

CREATE TABLE recurring_transactions (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    title VARCHAR(200) NOT NULL,
    source_account_id VARCHAR(128) NOT NULL,
    destination_account_id VARCHAR(128),
    category_id VARCHAR(128),
    type VARCHAR(16) NOT NULL CHECK (type IN ('income', 'expense', 'transfer')),
    amount_minor BIGINT NOT NULL CHECK (amount_minor > 0),
    currency_code CHAR(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    frequency VARCHAR(24) NOT NULL,
    interval_count INTEGER NOT NULL DEFAULT 1 CHECK (interval_count > 0),
    interval_unit VARCHAR(16) NOT NULL DEFAULT 'months',
    start_date DATE NOT NULL,
    end_date DATE,
    next_execution_date DATE NOT NULL,
    last_executed_at TIMESTAMPTZ,
    is_flexible_amount BOOLEAN NOT NULL DEFAULT FALSE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    server_revision BIGINT NOT NULL DEFAULT 0 CHECK (server_revision >= 0),
    CONSTRAINT uq_recurring_owner_id UNIQUE (owner_id, id),
    CONSTRAINT fk_recurring_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_recurring_source FOREIGN KEY (owner_id, source_account_id, currency_code)
        REFERENCES accounts(owner_id, id, currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_recurring_destination FOREIGN KEY (owner_id, destination_account_id, currency_code)
        REFERENCES accounts(owner_id, id, currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_recurring_category FOREIGN KEY (owner_id, category_id)
        REFERENCES categories(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT ck_recurring_transfer_shape CHECK (
        (type = 'transfer' AND destination_account_id IS NOT NULL AND source_account_id <> destination_account_id)
        OR (type <> 'transfer' AND destination_account_id IS NULL)
    ),
    CONSTRAINT ck_recurring_date_range CHECK (end_date IS NULL OR end_date >= start_date)
);

CREATE TABLE transactions (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    source_account_id VARCHAR(128) NOT NULL,
    destination_account_id VARCHAR(128),
    category_id VARCHAR(128),
    recurring_transaction_id VARCHAR(128),
    type VARCHAR(16) NOT NULL CHECK (type IN ('income', 'expense', 'transfer', 'refund', 'reversal', 'adjustment')),
    amount_minor BIGINT NOT NULL CHECK (amount_minor > 0),
    currency_code CHAR(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    occurred_at_utc TIMESTAMPTZ NOT NULL,
    local_date DATE NOT NULL,
    timezone_id VARCHAR(64) NOT NULL,
    description TEXT,
    payee_payer VARCHAR(200),
    payment_method VARCHAR(80),
    reference_number VARCHAR(160),
    status VARCHAR(16) NOT NULL DEFAULT 'completed'
        CHECK (status IN ('completed', 'pending', 'failed', 'cancelled', 'reversed')),
    notes TEXT,
    is_reconciled BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    server_revision BIGINT NOT NULL DEFAULT 0 CHECK (server_revision >= 0),
    CONSTRAINT uq_transactions_owner_id UNIQUE (owner_id, id),
    CONSTRAINT fk_transactions_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_transactions_source FOREIGN KEY (owner_id, source_account_id, currency_code)
        REFERENCES accounts(owner_id, id, currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_transactions_destination FOREIGN KEY (owner_id, destination_account_id, currency_code)
        REFERENCES accounts(owner_id, id, currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_transactions_category FOREIGN KEY (owner_id, category_id)
        REFERENCES categories(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_transactions_recurring FOREIGN KEY (owner_id, recurring_transaction_id)
        REFERENCES recurring_transactions(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT ck_transactions_transfer_shape CHECK (
        (type = 'transfer' AND destination_account_id IS NOT NULL AND source_account_id <> destination_account_id)
        OR (type <> 'transfer' AND destination_account_id IS NULL)
    )
);

CREATE TABLE budgets (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    name VARCHAR(160),
    scope VARCHAR(16) NOT NULL CHECK (scope IN ('category', 'account', 'overall')),
    period_type VARCHAR(16) NOT NULL CHECK (period_type IN ('weekly', 'monthly', 'quarterly', 'yearly', 'custom')),
    category_id VARCHAR(128),
    account_id VARCHAR(128),
    amount_limit_minor BIGINT NOT NULL CHECK (amount_limit_minor > 0),
    currency_code CHAR(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    start_date DATE NOT NULL,
    end_date DATE NOT NULL,
    is_recurring BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    server_revision BIGINT NOT NULL DEFAULT 0 CHECK (server_revision >= 0),
    CONSTRAINT uq_budgets_owner_id UNIQUE (owner_id, id),
    CONSTRAINT fk_budgets_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_budgets_category FOREIGN KEY (owner_id, category_id)
        REFERENCES categories(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_budgets_account FOREIGN KEY (owner_id, account_id)
        REFERENCES accounts(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT ck_budgets_scope_shape CHECK (
        (scope = 'category' AND category_id IS NOT NULL AND account_id IS NULL)
        OR (scope = 'account' AND account_id IS NOT NULL AND category_id IS NULL)
        OR (scope = 'overall' AND category_id IS NULL AND account_id IS NULL)
    ),
    CONSTRAINT ck_budgets_date_range CHECK (end_date >= start_date)
);

CREATE TABLE loans (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    account_id VARCHAR(128) NOT NULL,
    borrower_lender_name VARCHAR(200) NOT NULL,
    loan_type VARCHAR(24) NOT NULL CHECK (loan_type IN ('borrowed', 'lent')),
    principal_minor BIGINT NOT NULL CHECK (principal_minor > 0),
    outstanding_minor BIGINT NOT NULL CHECK (outstanding_minor >= 0),
    currency_code CHAR(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    interest_rate NUMERIC(9, 6) NOT NULL DEFAULT 0 CHECK (interest_rate >= 0),
    is_flexible_interest BOOLEAN NOT NULL DEFAULT FALSE,
    term_months INTEGER NOT NULL DEFAULT 12 CHECK (term_months > 0),
    emi_amount_minor BIGINT NOT NULL DEFAULT 0 CHECK (emi_amount_minor >= 0),
    start_date DATE NOT NULL,
    status VARCHAR(16) NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'closed', 'defaulted')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    server_revision BIGINT NOT NULL DEFAULT 0 CHECK (server_revision >= 0),
    CONSTRAINT uq_loans_owner_id UNIQUE (owner_id, id),
    CONSTRAINT fk_loans_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_loans_account_currency FOREIGN KEY (owner_id, account_id, currency_code)
        REFERENCES accounts(owner_id, id, currency_code) ON DELETE RESTRICT
);

CREATE TABLE loan_repayments (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    loan_id VARCHAR(128) NOT NULL,
    account_id VARCHAR(128) NOT NULL,
    transaction_id VARCHAR(128),
    payment_minor BIGINT NOT NULL CHECK (payment_minor > 0),
    principal_minor BIGINT NOT NULL CHECK (principal_minor >= 0),
    interest_minor BIGINT NOT NULL CHECK (interest_minor >= 0),
    currency_code CHAR(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    payment_date DATE NOT NULL,
    notes TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_loan_repayments_owner_id UNIQUE (owner_id, id),
    CONSTRAINT uq_loan_repayments_transaction UNIQUE (owner_id, transaction_id),
    CONSTRAINT fk_loan_repayments_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_loan_repayments_loan FOREIGN KEY (owner_id, loan_id)
        REFERENCES loans(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_loan_repayments_account FOREIGN KEY (owner_id, account_id, currency_code)
        REFERENCES accounts(owner_id, id, currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_loan_repayments_transaction FOREIGN KEY (owner_id, transaction_id)
        REFERENCES transactions(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT ck_loan_repayment_split CHECK (payment_minor = principal_minor + interest_minor)
);

CREATE TABLE payment_records (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    recurring_transaction_id VARCHAR(128),
    transaction_id VARCHAR(128),
    title VARCHAR(200) NOT NULL,
    source_account_id VARCHAR(128) NOT NULL,
    destination_account_id VARCHAR(128),
    category_id VARCHAR(128),
    type VARCHAR(16) NOT NULL CHECK (type IN ('income', 'expense', 'transfer')),
    amount_minor BIGINT NOT NULL CHECK (amount_minor > 0),
    currency_code CHAR(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    due_date DATE NOT NULL,
    status VARCHAR(16) NOT NULL DEFAULT 'scheduled'
        CHECK (status IN ('scheduled', 'completed', 'skipped', 'failed', 'cancelled')),
    execution_date TIMESTAMPTZ,
    notes TEXT,
    failure_reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_payment_records_owner_id UNIQUE (owner_id, id),
    CONSTRAINT fk_payment_records_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_payment_records_recurring FOREIGN KEY (owner_id, recurring_transaction_id)
        REFERENCES recurring_transactions(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_payment_records_transaction FOREIGN KEY (owner_id, transaction_id)
        REFERENCES transactions(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_payment_records_source FOREIGN KEY (owner_id, source_account_id, currency_code)
        REFERENCES accounts(owner_id, id, currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_payment_records_destination FOREIGN KEY (owner_id, destination_account_id, currency_code)
        REFERENCES accounts(owner_id, id, currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_payment_records_category FOREIGN KEY (owner_id, category_id)
        REFERENCES categories(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT ck_payment_records_transfer_shape CHECK (
        (type = 'transfer' AND destination_account_id IS NOT NULL AND destination_account_id <> source_account_id)
        OR (type <> 'transfer' AND destination_account_id IS NULL)
    )
);

CREATE TABLE financial_goals (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    name VARCHAR(160) NOT NULL,
    target_minor BIGINT NOT NULL CHECK (target_minor > 0),
    current_minor BIGINT NOT NULL DEFAULT 0 CHECK (current_minor >= 0),
    currency_code CHAR(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    target_date DATE NOT NULL,
    linked_account_id VARCHAR(128),
    icon VARCHAR(80) NOT NULL DEFAULT 'savings',
    is_completed BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    server_revision BIGINT NOT NULL DEFAULT 0 CHECK (server_revision >= 0),
    CONSTRAINT uq_financial_goals_owner_id UNIQUE (owner_id, id),
    CONSTRAINT fk_financial_goals_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_financial_goals_account FOREIGN KEY (owner_id, linked_account_id)
        REFERENCES accounts(owner_id, id) ON DELETE RESTRICT
);

CREATE TABLE investments (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    name VARCHAR(160) NOT NULL,
    type VARCHAR(32) NOT NULL,
    account_id VARCHAR(128),
    invested_minor BIGINT NOT NULL DEFAULT 0 CHECK (invested_minor >= 0),
    current_value_minor BIGINT NOT NULL DEFAULT 0 CHECK (current_value_minor >= 0),
    maturity_amount_minor BIGINT CHECK (maturity_amount_minor IS NULL OR maturity_amount_minor >= 0),
    currency_code CHAR(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    expected_return_rate NUMERIC(9, 6) NOT NULL DEFAULT 0 CHECK (expected_return_rate >= 0),
    start_date DATE NOT NULL,
    maturity_date DATE,
    frequency VARCHAR(24),
    notes TEXT,
    status VARCHAR(16) NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'matured', 'closed')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    server_revision BIGINT NOT NULL DEFAULT 0 CHECK (server_revision >= 0),
    CONSTRAINT uq_investments_owner_id UNIQUE (owner_id, id),
    CONSTRAINT fk_investments_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_investments_account FOREIGN KEY (owner_id, account_id)
        REFERENCES accounts(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT ck_investments_date_range CHECK (maturity_date IS NULL OR maturity_date >= start_date)
);

CREATE TABLE attachments (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    transaction_id VARCHAR(128),
    account_id VARCHAR(128),
    file_name VARCHAR(255) NOT NULL,
    content_type VARCHAR(160) NOT NULL,
    file_size BIGINT NOT NULL DEFAULT 0 CHECK (file_size >= 0),
    storage_ref TEXT NOT NULL,
    checksum_sha256 BYTEA NOT NULL CHECK (octet_length(checksum_sha256) = 32),
    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    server_revision BIGINT NOT NULL DEFAULT 0 CHECK (server_revision >= 0),
    CONSTRAINT uq_attachments_owner_id UNIQUE (owner_id, id),
    CONSTRAINT fk_attachments_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_attachments_transaction FOREIGN KEY (owner_id, transaction_id)
        REFERENCES transactions(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_attachments_account FOREIGN KEY (owner_id, account_id)
        REFERENCES accounts(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT ck_attachments_parent CHECK (transaction_id IS NOT NULL OR account_id IS NOT NULL)
);

CREATE TABLE account_adjustments (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    account_id VARCHAR(128) NOT NULL,
    transaction_id VARCHAR(128),
    previous_balance_minor BIGINT NOT NULL,
    new_balance_minor BIGINT NOT NULL,
    adjustment_delta_minor BIGINT NOT NULL,
    currency_code CHAR(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    adjustment_type VARCHAR(16) NOT NULL CHECK (adjustment_type IN ('increase', 'decrease', 'correction')),
    reason TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_account_adjustments_owner_id UNIQUE (owner_id, id),
    CONSTRAINT fk_account_adjustments_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_account_adjustments_account FOREIGN KEY (owner_id, account_id, currency_code)
        REFERENCES accounts(owner_id, id, currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_account_adjustments_transaction FOREIGN KEY (owner_id, transaction_id)
        REFERENCES transactions(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT ck_account_adjustments_delta CHECK (
        new_balance_minor = previous_balance_minor + adjustment_delta_minor
    )
);

CREATE TABLE audit_logs (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    actor_device_id VARCHAR(128),
    entity_type VARCHAR(48) NOT NULL,
    entity_id VARCHAR(128) NOT NULL,
    action VARCHAR(24) NOT NULL,
    previous_value JSONB,
    new_value JSONB,
    occurred_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    correlation_id VARCHAR(128),
    entity_revision BIGINT CHECK (entity_revision IS NULL OR entity_revision >= 0),
    CONSTRAINT fk_audit_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_audit_device FOREIGN KEY (owner_id, actor_device_id)
        REFERENCES devices(owner_id, id) ON DELETE RESTRICT
);

CREATE TABLE settings (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    namespace VARCHAR(80) NOT NULL DEFAULT 'app',
    setting_key VARCHAR(120) NOT NULL,
    value_json JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_settings_owner_key UNIQUE (owner_id, namespace, setting_key),
    CONSTRAINT fk_settings_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
);

CREATE TABLE sync_receipts (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    device_id VARCHAR(128) NOT NULL,
    idempotency_key VARCHAR(128) NOT NULL,
    payload_sha256 BYTEA NOT NULL CHECK (octet_length(payload_sha256) = 32),
    entity_type VARCHAR(48) NOT NULL,
    entity_id VARCHAR(128) NOT NULL,
    applied_revision BIGINT NOT NULL CHECK (applied_revision >= 0),
    response_json JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_sync_receipts_owner_key UNIQUE (owner_id, idempotency_key),
    CONSTRAINT fk_sync_receipts_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_sync_receipts_device FOREIGN KEY (owner_id, device_id)
        REFERENCES devices(owner_id, id) ON DELETE RESTRICT
);

CREATE TABLE sync_change_log (
    change_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    server_revision BIGINT NOT NULL CHECK (server_revision > 0),
    entity_type VARCHAR(48) NOT NULL,
    entity_id VARCHAR(128) NOT NULL,
    operation VARCHAR(16) NOT NULL CHECK (operation IN ('upsert', 'tombstone')),
    payload_version INTEGER NOT NULL CHECK (payload_version > 0),
    payload_json JSONB,
    occurred_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_sync_change_owner_revision UNIQUE (owner_id, server_revision),
    CONSTRAINT fk_sync_change_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT ck_sync_change_tombstone CHECK (operation <> 'tombstone' OR payload_json IS NULL)
);

CREATE INDEX idx_devices_owner_active ON devices (owner_id, revoked_at);
CREATE INDEX idx_accounts_owner_status ON accounts (owner_id, status) WHERE deleted_at IS NULL;
CREATE INDEX idx_categories_owner_type ON categories (owner_id, type) WHERE deleted_at IS NULL;
CREATE INDEX idx_transactions_owner_time ON transactions (owner_id, occurred_at_utc DESC, id DESC)
    WHERE deleted_at IS NULL;
CREATE INDEX idx_transactions_owner_source_time ON transactions (owner_id, source_account_id, occurred_at_utc DESC)
    WHERE deleted_at IS NULL;
CREATE INDEX idx_transactions_owner_destination_time ON transactions (owner_id, destination_account_id, occurred_at_utc DESC)
    WHERE deleted_at IS NULL AND destination_account_id IS NOT NULL;
CREATE INDEX idx_transactions_owner_category_time ON transactions (owner_id, category_id, occurred_at_utc DESC)
    WHERE deleted_at IS NULL AND category_id IS NOT NULL;
CREATE INDEX idx_budgets_owner_period ON budgets (owner_id, start_date, end_date) WHERE deleted_at IS NULL;
CREATE INDEX idx_recurring_owner_due ON recurring_transactions (owner_id, next_execution_date)
    WHERE is_active AND deleted_at IS NULL;
CREATE INDEX idx_payments_owner_status_due ON payment_records (owner_id, status, due_date);
CREATE INDEX idx_loans_owner_account_status ON loans (owner_id, account_id, status) WHERE deleted_at IS NULL;
CREATE INDEX idx_repayments_owner_loan_date ON loan_repayments (owner_id, loan_id, payment_date DESC);
CREATE INDEX idx_goals_owner_date ON financial_goals (owner_id, target_date) WHERE deleted_at IS NULL;
CREATE INDEX idx_investments_owner_account_status ON investments (owner_id, account_id, status)
    WHERE deleted_at IS NULL;
CREATE INDEX idx_attachments_owner_transaction ON attachments (owner_id, transaction_id)
    WHERE transaction_id IS NOT NULL AND deleted_at IS NULL;
CREATE INDEX idx_attachments_owner_account ON attachments (owner_id, account_id)
    WHERE account_id IS NOT NULL AND deleted_at IS NULL;
CREATE INDEX idx_account_adjustments_owner_account_time
    ON account_adjustments (owner_id, account_id, created_at DESC);
CREATE INDEX idx_audit_owner_entity_time ON audit_logs (owner_id, entity_type, entity_id, occurred_at_utc DESC);
CREATE INDEX idx_sync_receipts_created ON sync_receipts (created_at);
CREATE INDEX idx_sync_changes_owner_revision ON sync_change_log (owner_id, server_revision);
