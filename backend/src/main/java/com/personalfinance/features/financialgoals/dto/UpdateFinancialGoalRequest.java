package com.personalfinance.features.financialgoals.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import java.time.LocalDate;

public record UpdateFinancialGoalRequest(
        @NotBlank @Size(max = 160) String name,
        @NotNull @Positive Long targetMinor,
        @NotNull @PositiveOrZero Long currentMinor,
        @NotBlank @Pattern(regexp = "^[A-Z]{3}$") String currencyCode,
        @NotNull LocalDate targetDate,
        @Size(max = 128) String linkedAccountId,
        @Size(max = 80) String icon
) { }
