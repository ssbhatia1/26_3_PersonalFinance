package com.personalfinance.features.forecasting;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/v1/forecast")
public class ForecastController {
    private final TransactionRepository transactions;
    private final CurrentUserContext currentUserContext;

    public ForecastController(TransactionRepository transactions, CurrentUserContext currentUserContext) {
        this.transactions = transactions;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping
    public ApiResponse<Map<String, Object>> forecast(
            @RequestParam(defaultValue = "6") int months,
            @RequestParam(defaultValue = "3") int historyMonths) {
        int safeMonths = Math.max(1, Math.min(months, 24));
        int safeHistory = Math.max(1, Math.min(historyMonths, 60));
        String owner = currentUserContext.requireCurrentPrincipalName();
        Instant start = Instant.now().minus(safeHistory * 30L, ChronoUnit.DAYS);

        long incomeMinor = 0;
        long expenseMinor = 0;
        List<TransactionEntity> ownerTransactions = transactions.findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc(owner);
        for (TransactionEntity tx : ownerTransactions) {
            if (tx.getStatus() != TransactionStatus.COMPLETED
                    || tx.getOccurredAtUtc().isBefore(start)) {
                continue;
            }
            if (tx.getType() == TransactionType.INCOME) {
                incomeMinor += tx.getAmountMinor();
            } else if (tx.getType() == TransactionType.EXPENSE) {
                expenseMinor += tx.getAmountMinor();
            }
        }
        double divisor = safeHistory;
        double monthlyIncome = incomeMinor / 100.0 / divisor;
        double monthlyExpense = expenseMinor / 100.0 / divisor;
        double monthlySavings = monthlyIncome - monthlyExpense;

        return ApiResponse.ok("Forecast calculated", Map.of(
                "horizonMonths", safeMonths,
                "historyMonths", safeHistory,
                "monthlyIncome", monthlyIncome,
                "monthlyExpense", monthlyExpense,
                "monthlySavings", monthlySavings,
                "projectedIncome", monthlyIncome * safeMonths,
                "projectedExpense", monthlyExpense * safeMonths,
                "projectedSavings", monthlySavings * safeMonths,
                "method", "average_completed_history",
                "isEstimate", true
        ));
    }
}
