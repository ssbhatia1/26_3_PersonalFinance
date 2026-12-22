package com.personalfinance.features.recurringtransactions.dto;

import com.personalfinance.features.recurringtransactions.entity.Frequency;
import com.personalfinance.features.recurringtransactions.entity.RecurringType;

import java.time.Instant;
import java.time.LocalDate;

public record RecurringTransactionResponse(
        String id, String title, String sourceAccountId, String destinationAccountId, String categoryId,
        RecurringType type, long amountMinor, String currencyCode, Frequency frequency,
        int intervalCount, String intervalUnit, LocalDate startDate, LocalDate endDate,
        LocalDate nextExecutionDate, Instant lastExecutedAt, boolean flexibleAmount,
        boolean active, Instant createdAt, Instant updatedAt
) { }
