package com.personalfinance.features.dashboard.dto;

import java.math.BigDecimal;
import java.math.BigInteger;
import java.util.List;

public record BudgetSummaryResponse(long activeBudgetCount, List<CurrencyBudgetSummary> byCurrency,
                                    List<BudgetItem> activeBudgets) {
    public record CurrencyBudgetSummary(String currencyCode, long budgetCount, BigInteger limitMinor,
                                        BigInteger spentMinor, BigInteger remainingMinor,
                                        BigDecimal utilizationPercent, long exceededBudgetCount) { }
    public record BudgetItem(String id, String name, String scope, String periodType, String currencyCode,
                             long limitMinor, long spentMinor, long remainingMinor,
                             BigDecimal utilizationPercent, boolean exceeded) { }
}
