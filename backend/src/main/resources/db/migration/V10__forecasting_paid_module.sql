CREATE TABLE IF NOT EXISTS financial_forecasts (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    base_currency VARCHAR(3) NOT NULL,
    horizon_months INTEGER NOT NULL CHECK (horizon_months BETWEEN 1 AND 24),
    projected_income_minor BIGINT NOT NULL,
    projected_expense_minor BIGINT NOT NULL,
    projected_savings_minor BIGINT NOT NULL,
    assumptions_json TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (owner_id, id),
    FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_financial_forecasts_owner_created
    ON financial_forecasts(owner_id, created_at DESC);
