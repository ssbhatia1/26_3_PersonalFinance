CREATE TABLE IF NOT EXISTS tax_profiles (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    jurisdiction VARCHAR(16) NOT NULL,
    tax_year VARCHAR(16) NOT NULL,
    taxable_income_minor BIGINT NOT NULL,
    deductions_minor BIGINT NOT NULL DEFAULT 0,
    effective_rate NUMERIC(7,4) NOT NULL DEFAULT 0,
    estimated_tax_minor BIGINT NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (owner_id, id),
    FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE
);
