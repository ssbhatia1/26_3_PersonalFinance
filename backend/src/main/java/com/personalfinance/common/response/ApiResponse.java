package com.personalfinance.common.response;

import java.time.Instant;

/**
 * Standard envelope for successful REST responses.
 */
public record ApiResponse<T>(
        Instant timestamp,
        boolean success,
        String message,
        T data
) {
    public static <T> ApiResponse<T> ok(String message, T data) {
        return new ApiResponse<>(Instant.now(), true, message, data);
    }
}
