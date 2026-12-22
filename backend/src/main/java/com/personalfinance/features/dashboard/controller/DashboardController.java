package com.personalfinance.features.dashboard.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.dashboard.dto.AccountSummaryResponse;
import com.personalfinance.features.dashboard.dto.DashboardSummaryResponse;
import com.personalfinance.features.dashboard.dto.IncomeExpenseSummaryResponse;
import com.personalfinance.features.dashboard.dto.TransactionSummaryResponse;
import com.personalfinance.features.dashboard.service.DashboardService;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.validation.annotation.Validated;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.LocalDate;

@RestController
@Validated
@RequestMapping("/api/v1/dashboard")
@SecurityRequirement(name = "bearerAuth")
public class DashboardController {
    private final DashboardService dashboardService;
    private final CurrentUserContext currentUserContext;

    public DashboardController(DashboardService dashboardService, CurrentUserContext currentUserContext) {
        this.dashboardService = dashboardService;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping({"", "/summary"})
    public ApiResponse<DashboardSummaryResponse> summary(
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate startDate,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate endDate) {
        return ApiResponse.ok("Dashboard loaded", dashboardService.summary(
                currentUserContext.requireCurrentPrincipalName(), startDate, endDate));
    }

    @GetMapping("/accounts")
    public ApiResponse<AccountSummaryResponse> accounts() {
        return ApiResponse.ok("Dashboard accounts loaded",
                dashboardService.accounts(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/income-expenses")
    public ApiResponse<IncomeExpenseSummaryResponse> incomeExpenses(
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate startDate,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate endDate) {
        return ApiResponse.ok("Dashboard income and expenses loaded", dashboardService.incomeExpenses(
                currentUserContext.requireCurrentPrincipalName(), startDate, endDate));
    }

    @GetMapping("/recent-transactions")
    public ApiResponse<TransactionSummaryResponse> recentTransactions(
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate startDate,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate endDate,
            @RequestParam(defaultValue = "10") @Min(1) @Max(100) int limit) {
        return ApiResponse.ok("Recent dashboard transactions loaded", dashboardService.recentTransactions(
                currentUserContext.requireCurrentPrincipalName(), startDate, endDate, limit));
    }
}
