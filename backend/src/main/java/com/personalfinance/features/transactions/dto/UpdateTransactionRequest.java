package com.personalfinance.features.transactions.dto;

import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;

import java.time.Instant;
import java.time.LocalDate;

public record UpdateTransactionRequest(
        @NotNull TransactionType type,
        @NotBlank @Size(max = 128) String sourceAccountId,
        @Size(max = 128) String destinationAccountId,
        @Size(max = 128) String categoryId,
        @NotNull @Positive Long amountMinor,
        @NotBlank @Pattern(regexp = "^[A-Z]{3}$") String currencyCode,
        @NotNull Instant occurredAtUtc,
        @NotNull LocalDate localDate,
        @NotBlank @Size(max = 64) String timezoneId,
        String description,
        @Size(max = 200) String payeePayer,
        @Size(max = 80) String paymentMethod,
        @Size(max = 160) String referenceNumber,
        @NotNull TransactionStatus status,
        String notes
) { }
