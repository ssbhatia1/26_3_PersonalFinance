package com.personalfinance.common.util;

/**
 * Shared constants for API versioning and future synchronization contracts.
 */
public final class SyncConstants {

    public static final String API_V1_PREFIX = "/api/v1";
    public static final String IDEMPOTENCY_HEADER = "X-Idempotency-Key";
    public static final String DEVICE_ID_HEADER = "X-Device-Id";

    private SyncConstants() {
    }
}
