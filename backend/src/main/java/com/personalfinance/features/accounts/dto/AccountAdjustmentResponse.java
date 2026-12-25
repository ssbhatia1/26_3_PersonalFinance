package com.personalfinance.features.accounts.dto;

import java.time.Instant;

public record AccountAdjustmentResponse(
        String id,
        String accountId,
        String transactionId,
        long previousBalanceMinor,
        long newBalanceMinor,
        long adjustmentDeltaMinor,
        String currencyCode,
        String adjustmentType,
        String reason,
        Instant createdAt
) {
}
