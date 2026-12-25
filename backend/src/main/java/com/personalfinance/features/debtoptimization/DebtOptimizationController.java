package com.personalfinance.features.debtoptimization;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.loans.entity.LoanEntity;
import com.personalfinance.features.loans.entity.LoanStatus;
import com.personalfinance.features.loans.entity.LoanType;
import com.personalfinance.features.loans.repository.LoanRepository;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/v1/debt-plan")
public class DebtOptimizationController {
    private final LoanRepository loans;
    private final CurrentUserContext currentUserContext;

    public DebtOptimizationController(LoanRepository loans, CurrentUserContext currentUserContext) {
        this.loans = loans;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping
    public ApiResponse<List<Map<String, Object>>> plan(
            @RequestParam(defaultValue = "snowball") String strategy) {
        String normalized = "avalanche".equalsIgnoreCase(strategy) ? "avalanche" : "snowball";
        String owner = currentUserContext.requireCurrentPrincipalName();
        List<LoanEntity> active = new ArrayList<>();
        for (LoanEntity loan : loans.findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDesc(owner)) {
            if (loan.getLoanType() == LoanType.BORROWED
                    && loan.getStatus() == LoanStatus.ACTIVE
                    && loan.getOutstandingMinor() > 0) {
                active.add(loan);
            }
        }
        active.sort(normalized.equals("avalanche")
                ? Comparator.comparing(LoanEntity::getInterestRate).reversed()
                : Comparator.comparingLong(LoanEntity::getOutstandingMinor));

        List<Map<String, Object>> plan = new ArrayList<>();
        for (int i = 0; i < active.size(); i++) {
            LoanEntity loan = active.get(i);
            plan.add(Map.of(
                    "loanId", loan.getId(),
                    "name", loan.getBorrowerLenderName(),
                    "balanceMinor", loan.getOutstandingMinor(),
                    "interestRate", loan.getInterestRate(),
                    "payoffOrder", i + 1
            ));
        }
        return ApiResponse.ok("Debt plan calculated", plan);
    }
}
