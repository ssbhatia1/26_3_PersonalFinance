CREATE TABLE statement_import_batches (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    account_id VARCHAR(128) NOT NULL,
    file_name VARCHAR(255) NOT NULL,
    format_type VARCHAR(32) NOT NULL,
    status VARCHAR(16) NOT NULL CHECK (status IN ('staged', 'reviewed', 'confirmed', 'cancelled', 'failed')),
    sha256 CHAR(64) NOT NULL,
    schema_version INTEGER NOT NULL DEFAULT 13,
    staged_count INTEGER NOT NULL DEFAULT 0 CHECK (staged_count >= 0),
    duplicate_count INTEGER NOT NULL DEFAULT 0 CHECK (duplicate_count >= 0),
    reconciled_count INTEGER NOT NULL DEFAULT 0 CHECK (reconciled_count >= 0),
    error_message TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_statement_batch_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_statement_batch_account FOREIGN KEY (owner_id, account_id)
        REFERENCES accounts(owner_id, id) ON DELETE RESTRICT
);

CREATE TABLE statement_import_staging (
    id VARCHAR(128) PRIMARY KEY,
    batch_id VARCHAR(128) NOT NULL,
    owner_id VARCHAR(128) NOT NULL,
    account_id VARCHAR(128) NOT NULL,
    transaction_date DATE NOT NULL,
    description TEXT,
    reference_number VARCHAR(160),
    amount_minor BIGINT NOT NULL CHECK (amount_minor > 0),
    direction VARCHAR(16) NOT NULL CHECK (direction IN ('inflow', 'outflow', 'unknown')),
    currency_code CHAR(3) NOT NULL,
    duplicate_of_transaction_id VARCHAR(128),
    review_status VARCHAR(16) NOT NULL CHECK (review_status IN ('pending', 'matched', 'duplicate', 'confirmed', 'rejected')),
    confidence NUMERIC(5,4) NOT NULL DEFAULT 0 CHECK (confidence >= 0 AND confidence <= 1),
    raw_row_json JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_statement_staging_batch FOREIGN KEY (batch_id) REFERENCES statement_import_batches(id) ON DELETE CASCADE,
    CONSTRAINT fk_statement_staging_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_statement_staging_account FOREIGN KEY (owner_id, account_id)
        REFERENCES accounts(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_statement_staging_duplicate FOREIGN KEY (owner_id, duplicate_of_transaction_id)
        REFERENCES transactions(owner_id, id) ON DELETE SET NULL
);

CREATE INDEX ix_statement_staging_batch_status
    ON statement_import_staging(batch_id, review_status);
