package com.personalfinance.common.exception;

/** Raised when an idempotency key is replayed with a different operation payload. */
public class IdempotencyKeyReuseException extends ConflictException {
    public IdempotencyKeyReuseException() {
        super("Idempotency key was reused with a different payload");
    }
}
