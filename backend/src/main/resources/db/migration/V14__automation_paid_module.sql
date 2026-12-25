CREATE TABLE IF NOT EXISTS automation_rules (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    name VARCHAR(160) NOT NULL,
    trigger_type VARCHAR(32) NOT NULL CHECK (trigger_type IN ('expense_over')),
    threshold_minor BIGINT NOT NULL CHECK (threshold_minor >= 0),
    action_type VARCHAR(32) NOT NULL CHECK (action_type IN ('flag_for_review')),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (owner_id, id),
    FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS automation_executions (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    rule_id VARCHAR(128) NOT NULL,
    transaction_id VARCHAR(128),
    outcome VARCHAR(16) NOT NULL CHECK (outcome IN ('would_trigger', 'triggered', 'skipped')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE,
    FOREIGN KEY (rule_id) REFERENCES automation_rules(id) ON DELETE CASCADE
);
