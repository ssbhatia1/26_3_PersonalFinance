package com.personalfinance.features.budgets.dto;

import com.personalfinance.features.budgets.entity.BudgetPeriodType;
import com.personalfinance.features.budgets.entity.BudgetScope;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;

public record BudgetResponse(
        String id, String name, BudgetScope scope, BudgetPeriodType periodType, String categoryId,
        String accountId, long amountLimitMinor, String currencyCode, LocalDate startDate,
        LocalDate endDate, boolean recurring, long spentMinor, long remainingMinor,
        BigDecimal utilizationPercent, Instant createdAt, Instant updatedAt
) { }
