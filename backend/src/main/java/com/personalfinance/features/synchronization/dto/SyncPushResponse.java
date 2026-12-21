package com.personalfinance.features.synchronization.dto;

import java.util.List;

public record SyncPushResponse(List<Result> results) {
    public record Result(String idempotencyKey, String status, long serverRevision, Long currentRevision,
                         String errorCode, String errorMessage) {
        public Result(String idempotencyKey, String status, long serverRevision, Long currentRevision) {
            this(idempotencyKey, status, serverRevision, currentRevision, null, null);
        }
    }
}
