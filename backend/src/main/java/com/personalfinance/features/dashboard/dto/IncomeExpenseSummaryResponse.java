package com.personalfinance.features.dashboard.dto;

import java.math.BigInteger;
import java.time.LocalDate;
import java.util.List;

public record IncomeExpenseSummaryResponse(LocalDate startDate, LocalDate endDate,
                                           List<CurrencyFlow> byCurrency,
                                           List<CategorySpending> categorySpending,
                                           List<MonthlyTrend> monthlyTrend) {
    public record CurrencyFlow(String currencyCode, BigInteger incomeMinor, BigInteger expenseMinor,
                               BigInteger netCashFlowMinor, long incomeTransactionCount,
                               long expenseTransactionCount) { }
    public record CategorySpending(String currencyCode, String categoryId, String categoryName,
                                   BigInteger expenseMinor) { }
    public record MonthlyTrend(String month, String currencyCode, BigInteger incomeMinor,
                               BigInteger expenseMinor) { }
}
