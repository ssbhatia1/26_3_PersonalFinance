package com.personalfinance.features.accounts.dto;

import com.personalfinance.features.accounts.entity.AccountStatus;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;

public record AccountResponse(
        String id,
        String name,
        String type,
        String institution,
        String maskedReference,
        long openingBalanceMinor,
        long currentBalanceMinor,
        String currencyCode,
        AccountStatus status,
        long creditLimitMinor,
        BigDecimal interestRate,
        LocalDate openedAt,
        String notes,
        Instant createdAt,
        Instant updatedAt
) {
}
