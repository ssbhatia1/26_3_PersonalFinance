package com.personalfinance.features.debtplanner.dto;

import jakarta.validation.constraints.Min;

import java.math.BigDecimal;
import java.util.List;
import java.util.Map;

public final class DebtPlannerDtos {
    private DebtPlannerDtos() { }

    public record SimulateDebtPayoffRequest(
            @Min(0) Long extraMonthlyPaymentMinor,
            Map<String, @Min(0) Long> extraMonthlyPaymentMinorByCurrency
    ) {
        public SimulateDebtPayoffRequest(long extraMonthlyPaymentMinor) {
            this(extraMonthlyPaymentMinor, null);
        }
    }

    public record DebtLoanSummaryItem(
            String loanId,
            String borrowerLenderName,
            String accountId,
            String currencyCode,
            String loanType,
            String status,
            long principalMinor,
            long outstandingMinor,
            BigDecimal interestRate,
            int termMonths,
            long minimumMonthlyPaymentMinor,
            String minimumPaymentSource,
            long historicalRepaidMinor,
            boolean eligibleForOptimization,
            String exclusionReason
    ) { }

    public record DebtPayoffScheduleItem(
            String loanId,
            String lenderName,
            long startingBalanceMinor,
            BigDecimal annualRate,
            long minimumMonthlyPaymentMinor,
            int payoffMonth,
            long totalInterestPaidMinor,
            long totalPaidMinor
    ) { }

    public record DebtStrategyComparison(
            String strategy,
            String currencyCode,
            int totalMonths,
            int monthsSavedVsBaseline,
            long totalPrincipalPaidMinor,
            long totalInterestPaidMinor,
            long interestSavedVsBaselineMinor,
            long totalPaidMinor,
            boolean completedWithinHorizon,
            List<String> payoffOrder,
            List<DebtPayoffScheduleItem> loanResults
    ) { }

    public record CurrencyDebtPlanResponse(
            String currencyCode,
            long totalBorrowedOutstandingMinor,
            long totalLentReceivableMinor,
            int activeBorrowedCount,
            int activeLentCount,
            int closedCount,
            long extraMonthlyPaymentAssumedMinor,
            List<DebtLoanSummaryItem> loans,
            List<DebtLoanSummaryItem> excludedFromOptimization,
            DebtStrategyComparison baseline,
            DebtStrategyComparison avalanche,
            DebtStrategyComparison snowball,
            String recommendedStrategy,
            String recommendationReason,
            List<String> assumptions
    ) { }
}
