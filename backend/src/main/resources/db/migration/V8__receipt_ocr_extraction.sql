-- V8: Module #38 Receipt OCR and Extraction persistence.
-- Enforces strict owner isolation, attachment linkage, idempotent processing,
-- and one-time confirmation into canonical transactions.

CREATE TABLE receipt_ocr_records (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    attachment_id VARCHAR(128) NOT NULL,
    account_id VARCHAR(128),
    confirmed_transaction_id VARCHAR(128),
    provider_name VARCHAR(64) NOT NULL,
    ocr_status VARCHAR(24) NOT NULL
        CHECK (ocr_status IN ('pending', 'processing', 'completed', 'failed', 'blocked')),
    review_status VARCHAR(24) NOT NULL DEFAULT 'unreviewed'
        CHECK (review_status IN ('unreviewed', 'edited', 'confirmed', 'rejected')),
    raw_ocr_text TEXT,
    raw_provider_payload_json TEXT,
    merchant_name VARCHAR(200),
    receipt_date_time VARCHAR(64),
    currency_code CHAR(3)
        CHECK (currency_code IS NULL OR char_length(trim(currency_code)) = 3),
    total_amount_minor BIGINT CHECK (total_amount_minor IS NULL OR total_amount_minor >= 0),
    subtotal_amount_minor BIGINT CHECK (subtotal_amount_minor IS NULL OR subtotal_amount_minor >= 0),
    tax_amount_minor BIGINT CHECK (tax_amount_minor IS NULL OR tax_amount_minor >= 0),
    discount_amount_minor BIGINT CHECK (discount_amount_minor IS NULL OR discount_amount_minor >= 0),
    payment_method VARCHAR(80),
    line_items_json TEXT,
    field_confidence_json TEXT,
    warnings_json TEXT,
    error_code VARCHAR(80),
    error_message VARCHAR(1000),
    retry_count INTEGER NOT NULL DEFAULT 0 CHECK (retry_count >= 0),
    idempotency_key VARCHAR(160),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    processed_at TIMESTAMPTZ,
    confirmed_at TIMESTAMPTZ,
    CONSTRAINT uq_receipt_ocr_attachment UNIQUE (owner_id, attachment_id),
    CONSTRAINT uq_receipt_ocr_confirmed_tx UNIQUE (owner_id, confirmed_transaction_id),
    CONSTRAINT fk_receipt_ocr_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_receipt_ocr_attachment FOREIGN KEY (owner_id, attachment_id)
        REFERENCES attachments(owner_id, id) ON DELETE CASCADE,
    CONSTRAINT fk_receipt_ocr_account FOREIGN KEY (owner_id, account_id)
        REFERENCES accounts(owner_id, id) ON DELETE SET NULL,
    CONSTRAINT fk_receipt_ocr_transaction FOREIGN KEY (owner_id, confirmed_transaction_id)
        REFERENCES transactions(owner_id, id) ON DELETE SET NULL
);

CREATE INDEX ix_receipt_ocr_owner_status ON receipt_ocr_records (owner_id, ocr_status, created_at DESC);
CREATE INDEX ix_receipt_ocr_owner_review ON receipt_ocr_records (owner_id, review_status, created_at DESC);
