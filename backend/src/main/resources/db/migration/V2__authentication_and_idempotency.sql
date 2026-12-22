ALTER TABLE users
    ADD COLUMN password_hash VARCHAR(255);

CREATE TABLE refresh_tokens (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    device_id VARCHAR(128) NOT NULL,
    family_id VARCHAR(128) NOT NULL,
    token_hash CHAR(64) NOT NULL UNIQUE,
    issued_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ,
    replaced_by_hash CHAR(64),
    CONSTRAINT fk_refresh_tokens_owner FOREIGN KEY (owner_id)
        REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_refresh_tokens_device FOREIGN KEY (owner_id, device_id)
        REFERENCES devices(owner_id, id) ON DELETE RESTRICT,
    CONSTRAINT ck_refresh_tokens_expiry CHECK (expires_at > issued_at)
);

CREATE INDEX idx_refresh_tokens_family ON refresh_tokens (family_id);
CREATE INDEX idx_refresh_tokens_owner_device ON refresh_tokens (owner_id, device_id);
CREATE INDEX idx_refresh_tokens_expiry ON refresh_tokens (expires_at);

CREATE TABLE idempotency_receipts (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    idempotency_key VARCHAR(128) NOT NULL,
    operation VARCHAR(80) NOT NULL,
    payload_sha256 BYTEA NOT NULL CHECK (octet_length(payload_sha256) = 32),
    response_status INTEGER NOT NULL CHECK (response_status BETWEEN 200 AND 299),
    response_json JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_idempotency_receipts_owner_key UNIQUE (owner_id, idempotency_key),
    CONSTRAINT fk_idempotency_receipts_owner FOREIGN KEY (owner_id)
        REFERENCES users(id) ON DELETE RESTRICT
);

CREATE INDEX idx_idempotency_receipts_created ON idempotency_receipts (created_at);

CREATE TABLE owner_sync_cursors (
    owner_id VARCHAR(128) PRIMARY KEY,
    latest_revision BIGINT NOT NULL DEFAULT 0 CHECK (latest_revision >= 0),
    CONSTRAINT fk_owner_sync_cursors_owner FOREIGN KEY (owner_id)
        REFERENCES users(id) ON DELETE RESTRICT
);
