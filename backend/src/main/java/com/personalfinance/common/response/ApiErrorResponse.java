package com.personalfinance.common.response;

import java.time.Instant;

/**
 * Standardized API error payload matching the proposed REST API error contract.
 */
public record ApiErrorResponse(
        Instant timestamp,
        int status,
        String code,
        String message,
        String path
) {
    public static ApiErrorResponse of(int status, String code, String message, String path) {
        return new ApiErrorResponse(Instant.now(), status, code, message, path);
    }
}
