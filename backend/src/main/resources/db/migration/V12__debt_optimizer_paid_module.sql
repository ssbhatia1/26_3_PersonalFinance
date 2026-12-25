CREATE TABLE IF NOT EXISTS debt_plans (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    strategy VARCHAR(16) NOT NULL CHECK (strategy IN ('snowball', 'avalanche')),
    extra_monthly_payment_minor BIGINT NOT NULL DEFAULT 0,
    plan_json TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (owner_id, id),
    FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE
);
