package com.personalfinance.features.financialgoals.dto;

import java.math.BigInteger;
import java.util.List;

public record FinancialGoalSummaryResponse(long goalCount, long activeCount, long completedCount,
                                           long overdueCount, List<CurrencyGoalSummary> byCurrency) {
    public record CurrencyGoalSummary(String currencyCode, long goalCount, BigInteger targetMinor,
                                      BigInteger currentMinor, BigInteger remainingMinor) { }
}
