package com.personalfinance.features.taxplanning;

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

import java.time.LocalDate;
import java.util.Map;

@RestController
@RequestMapping("/api/v1/tax")
public class TaxPlanningController {
    private final TransactionRepository transactions;
    private final CurrentUserContext currentUserContext;

    public TaxPlanningController(TransactionRepository transactions,
                                 CurrentUserContext currentUserContext) {
        this.transactions = transactions;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping("/estimate")
    public ApiResponse<Map<String, Object>> estimate(
            @RequestParam(defaultValue = "IN") String jurisdiction,
            @RequestParam(defaultValue = "0") double effectiveRate,
            @RequestParam(required = false) Double taxableIncome) {
        String owner = currentUserContext.requireCurrentPrincipalName();
        long incomeMinor = 0;
        long expenseMinor = 0;
        for (TransactionEntity tx : transactions.findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc(owner)) {
            if (tx.getStatus() != TransactionStatus.COMPLETED) continue;
            if (tx.getType() == TransactionType.INCOME) incomeMinor += tx.getAmountMinor();
            if (tx.getType() == TransactionType.EXPENSE) expenseMinor += tx.getAmountMinor();
        }
        double gross = incomeMinor / 100.0;
        double inferredTaxable = taxableIncome == null ? gross : taxableIncome;
        double safeRate = Math.max(0, Math.min(effectiveRate, 100));
        double estimate = inferredTaxable * safeRate / 100.0;

        return ApiResponse.ok("Planning estimate calculated", Map.of(
                "jurisdiction", jurisdiction,
                "taxYear", LocalDate.now().getYear() + "-" + (LocalDate.now().getYear() + 1),
                "recordedIncome", gross,
                "recordedExpenses", expenseMinor / 100.0,
                "taxableIncome", Math.max(0, inferredTaxable),
                "effectiveRate", safeRate,
                "estimatedTax", Math.max(0, estimate),
                "disclaimer", "Planning estimate only; not filing advice or a calculation of current tax law"
        ));
    }
}
