package com.personalfinance.features.transactions.dto;

import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;

import java.time.Instant;
import java.time.LocalDate;

public record TransactionResponse(
        String id, String sourceAccountId, String destinationAccountId, String categoryId,
        TransactionType type, long amountMinor, String currencyCode, Instant occurredAtUtc,
        LocalDate localDate, String timezoneId, String description, String payeePayer,
        String paymentMethod, String referenceNumber, TransactionStatus status, String notes,
        boolean reconciled, Instant createdAt, Instant updatedAt
) { }
