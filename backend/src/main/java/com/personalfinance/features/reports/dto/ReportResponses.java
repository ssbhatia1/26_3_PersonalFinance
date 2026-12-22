package com.personalfinance.features.reports.dto;

import java.math.BigInteger;
import java.time.LocalDate;
import java.util.List;

public final class ReportResponses {
    private ReportResponses() { }

    public record CashFlow(LocalDate startDate, LocalDate endDate, List<CashFlowRow> currencies) { }
    public record CashFlowRow(String currencyCode, BigInteger incomeMinor, BigInteger expenseMinor,
                              BigInteger netCashFlowMinor, long incomeCount, long expenseCount) { }
    public record CategoryReport(LocalDate startDate, LocalDate endDate, String type,
                                 List<CategoryRow> categories) { }
    public record CategoryRow(String categoryId, String categoryName, String currencyCode,
                              BigInteger amountMinor, long transactionCount) { }
    public record MonthlyReport(LocalDate startDate, LocalDate endDate, List<MonthlyRow> months) { }
    public record MonthlyRow(String month, String currencyCode, BigInteger incomeMinor,
                             BigInteger expenseMinor, BigInteger netCashFlowMinor) { }
    public record AccountReport(LocalDate startDate, LocalDate endDate, List<AccountRow> accounts) { }
    public record AccountRow(String accountId, String accountName, String accountType,
                             String currencyCode, long currentBalanceMinor, BigInteger incomeMinor,
                             BigInteger expenseMinor, BigInteger transfersInMinor,
                             BigInteger transfersOutMinor) { }
    public record BudgetReport(LocalDate startDate, LocalDate endDate, List<BudgetRow> budgets) { }
    public record BudgetRow(String budgetId, String name, String scope, String periodType,
                            String currencyCode, BigInteger limitMinor, BigInteger actualMinor,
                            BigInteger remainingMinor, long transactionCount) { }
    public record LoanReport(LocalDate startDate, LocalDate endDate, List<LoanRow> currencies) { }
    public record LoanRow(String currencyCode, long activeLoans, BigInteger principalMinor,
                          BigInteger outstandingMinor, BigInteger paymentsMinor,
                          BigInteger principalPaidMinor, BigInteger interestPaidMinor,
                          long repaymentCount) { }
    public record InvestmentReport(List<InvestmentRow> investments) { }
    public record InvestmentRow(String currencyCode, String type, String status,
                                BigInteger investedMinor, BigInteger currentValueMinor,
                                BigInteger valueChangeMinor, long investmentCount) { }
    public record GoalReport(LocalDate startDate, LocalDate endDate, List<GoalRow> currencies) { }
    public record GoalRow(String currencyCode, long goalCount, long completedCount,
                          BigInteger targetMinor, BigInteger currentMinor,
                          BigInteger remainingMinor, long overdueCount) { }
}
