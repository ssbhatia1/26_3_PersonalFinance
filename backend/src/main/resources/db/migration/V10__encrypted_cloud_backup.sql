-- V10: Module #32 Encrypted Cloud Backup metadata persistence.
-- Stores ONLY ciphertext metadata and integrity hashes. Never stores passphrases,
-- KEKs, DEKs, or plaintext financial data.

CREATE TABLE cloud_backup_records (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    provider_name VARCHAR(64) NOT NULL,
    object_key VARCHAR(512),
    format_version INTEGER NOT NULL CHECK (format_version IN (1, 2)),
    cipher_suite VARCHAR(64) NOT NULL,
    schema_version INTEGER NOT NULL CHECK (schema_version >= 1),
    ciphertext_sha256 CHAR(64) NOT NULL CHECK (char_length(ciphertext_sha256) = 64),
    byte_size BIGINT NOT NULL CHECK (byte_size > 0),
    upload_status VARCHAR(24) NOT NULL
        CHECK (upload_status IN ('pending', 'uploaded', 'blocked', 'failed', 'deleted')),
    idempotency_key VARCHAR(160),
    retention_expires_at TIMESTAMPTZ,
    error_code VARCHAR(80),
    error_message VARCHAR(1000),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    CONSTRAINT uq_cloud_backup_owner_idempotency UNIQUE (owner_id, idempotency_key),
    CONSTRAINT fk_cloud_backup_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
);

CREATE INDEX ix_cloud_backup_owner_created ON cloud_backup_records (owner_id, created_at DESC);
