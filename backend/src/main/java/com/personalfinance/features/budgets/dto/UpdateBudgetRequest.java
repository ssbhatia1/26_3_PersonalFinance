package com.personalfinance.features.budgets.dto;

import com.personalfinance.features.budgets.entity.BudgetPeriodType;
import com.personalfinance.features.budgets.entity.BudgetScope;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;

import java.time.LocalDate;

public record UpdateBudgetRequest(
        @Size(max = 160) String name,
        @NotNull BudgetScope scope,
        @NotNull BudgetPeriodType periodType,
        @Size(max = 128) String categoryId,
        @Size(max = 128) String accountId,
        @NotNull @Positive Long amountLimitMinor,
        @NotNull @Pattern(regexp = "^[A-Z]{3}$") String currencyCode,
        @NotNull LocalDate startDate,
        @NotNull LocalDate endDate,
        @NotNull Boolean recurring
) { }
