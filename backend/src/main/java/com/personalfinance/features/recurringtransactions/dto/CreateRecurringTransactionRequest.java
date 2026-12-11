package com.personalfinance.features.recurringtransactions.dto;

import com.personalfinance.features.recurringtransactions.entity.Frequency;
import com.personalfinance.features.recurringtransactions.entity.RecurringType;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;

import java.time.LocalDate;

public record CreateRecurringTransactionRequest(
        @NotBlank @Size(max = 200) String title,
        @NotBlank @Size(max = 128) String sourceAccountId,
        @Size(max = 128) String destinationAccountId,
        @Size(max = 128) String categoryId,
        @NotNull RecurringType type,
        @NotNull @Positive Long amountMinor,
        @NotBlank @Pattern(regexp = "^[A-Z]{3}$") String currencyCode,
        @NotNull Frequency frequency,
        @Positive Integer intervalCount,
        @Size(max = 16) String intervalUnit,
        @NotNull LocalDate startDate,
        LocalDate endDate,
        @NotNull LocalDate nextExecutionDate,
        Boolean flexibleAmount
) { }
