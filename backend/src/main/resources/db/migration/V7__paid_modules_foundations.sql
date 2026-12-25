-- V7: Foundations for Paid Modules #45 (Tax Planning), #47 (Household Finance),
-- #48 (Advanced Automation & Rules), and #50 (Support & Diagnostics).
-- All tables enforce owner isolation via foreign keys to users(id) or composite (owner_id, id) keys.

CREATE TABLE tax_category_tags (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    category_id VARCHAR(128) NOT NULL,
    tax_classification VARCHAR(32) NOT NULL
        CHECK (tax_classification IN ('taxable_income', 'exempt_income', 'deductible_expense', 'tax_paid', 'non_taxable')),
    section_label VARCHAR(80),
    notes VARCHAR(500),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_tax_tag_owner_category UNIQUE (owner_id, category_id),
    CONSTRAINT fk_tax_tag_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_tax_tag_category FOREIGN KEY (owner_id, category_id)
        REFERENCES categories(owner_id, id) ON DELETE CASCADE
);

CREATE INDEX ix_tax_category_tags_owner ON tax_category_tags (owner_id, tax_classification);

CREATE TABLE households (
    id VARCHAR(128) PRIMARY KEY,
    name VARCHAR(120) NOT NULL,
    created_by_user_id VARCHAR(128) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_households_creator FOREIGN KEY (created_by_user_id) REFERENCES users(id) ON DELETE RESTRICT
);

CREATE TABLE household_members (
    id VARCHAR(128) PRIMARY KEY,
    household_id VARCHAR(128) NOT NULL,
    user_id VARCHAR(128) NOT NULL,
    role VARCHAR(24) NOT NULL CHECK (role IN ('owner', 'admin', 'contributor', 'viewer')),
    status VARCHAR(24) NOT NULL DEFAULT 'active' CHECK (status IN ('invited', 'active', 'revoked')),
    invited_by_user_id VARCHAR(128),
    invited_email VARCHAR(320),
    joined_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_household_member UNIQUE (household_id, user_id),
    CONSTRAINT fk_hm_household FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE,
    CONSTRAINT fk_hm_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
    CONSTRAINT fk_hm_inviter FOREIGN KEY (invited_by_user_id) REFERENCES users(id) ON DELETE SET NULL
);

CREATE INDEX ix_household_members_user ON household_members (user_id, status);

CREATE TABLE household_account_shares (
    id VARCHAR(128) PRIMARY KEY,
    household_id VARCHAR(128) NOT NULL,
    account_id VARCHAR(128) NOT NULL,
    owner_user_id VARCHAR(128) NOT NULL,
    permission VARCHAR(24) NOT NULL DEFAULT 'view' CHECK (permission IN ('view', 'transact', 'manage')),
    shared_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    revoked_at TIMESTAMPTZ,
    CONSTRAINT uq_household_account_share UNIQUE (household_id, account_id),
    CONSTRAINT fk_has_household FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE,
    CONSTRAINT fk_has_account_owner FOREIGN KEY (owner_user_id, account_id)
        REFERENCES accounts(owner_id, id) ON DELETE CASCADE
);

CREATE INDEX ix_household_account_shares_active ON household_account_shares (household_id, revoked_at);

CREATE TABLE automation_rules (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    name VARCHAR(120) NOT NULL,
    trigger_type VARCHAR(32) NOT NULL CHECK (trigger_type IN ('transaction_created', 'budget_threshold', 'bill_due')),
    condition_json TEXT NOT NULL,
    action_type VARCHAR(32) NOT NULL CHECK (action_type IN ('assign_category', 'create_notification', 'append_note')),
    action_json TEXT NOT NULL,
    priority INTEGER NOT NULL DEFAULT 100,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_automation_rule_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
);

CREATE INDEX ix_automation_rules_owner_priority ON automation_rules (owner_id, enabled, priority, created_at);

CREATE TABLE automation_rule_executions (
    id VARCHAR(128) PRIMARY KEY,
    rule_id VARCHAR(128) NOT NULL,
    owner_id VARCHAR(128) NOT NULL,
    target_entity_type VARCHAR(48) NOT NULL,
    target_entity_id VARCHAR(128) NOT NULL,
    dedup_key VARCHAR(200) NOT NULL,
    status VARCHAR(24) NOT NULL CHECK (status IN ('succeeded', 'failed', 'skipped')),
    summary VARCHAR(500) NOT NULL,
    error_message VARCHAR(1000),
    executed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_automation_execution_dedup UNIQUE (owner_id, rule_id, dedup_key),
    CONSTRAINT fk_are_rule FOREIGN KEY (rule_id) REFERENCES automation_rules(id) ON DELETE CASCADE,
    CONSTRAINT fk_are_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
);

CREATE INDEX ix_automation_executions_owner_time ON automation_rule_executions (owner_id, executed_at DESC);

CREATE TABLE support_requests (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    subject VARCHAR(160) NOT NULL,
    category VARCHAR(32) NOT NULL CHECK (category IN ('bug_report', 'data_recovery', 'billing_inquiry', 'feature_feedback', 'other')),
    description VARCHAR(5000) NOT NULL,
    status VARCHAR(32) NOT NULL DEFAULT 'local_draft'
        CHECK (status IN ('local_draft', 'ready_to_export', 'exported_for_support')),
    include_sanitized_diagnostics BOOLEAN NOT NULL DEFAULT TRUE,
    diagnostic_snapshot_json TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_support_request_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
);

CREATE INDEX ix_support_requests_owner_created ON support_requests (owner_id, created_at DESC);
