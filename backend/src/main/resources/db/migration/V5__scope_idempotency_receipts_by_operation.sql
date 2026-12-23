ALTER TABLE idempotency_receipts
    DROP CONSTRAINT uq_idempotency_receipts_owner_key;

ALTER TABLE idempotency_receipts
    ADD CONSTRAINT uq_idempotency_receipts_owner_operation_key
        UNIQUE (owner_id, operation, idempotency_key);
