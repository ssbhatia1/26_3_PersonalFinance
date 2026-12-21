package com.personalfinance.features.reports.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.reports.dto.ReportResponses.AccountReport;
import com.personalfinance.features.reports.dto.ReportResponses.BudgetReport;
import com.personalfinance.features.reports.dto.ReportResponses.CashFlow;
import com.personalfinance.features.reports.dto.ReportResponses.CategoryReport;
import com.personalfinance.features.reports.dto.ReportResponses.GoalReport;
import com.personalfinance.features.reports.dto.ReportResponses.InvestmentReport;
import com.personalfinance.features.reports.dto.ReportResponses.LoanReport;
import com.personalfinance.features.reports.dto.ReportResponses.MonthlyReport;
import com.personalfinance.features.reports.service.ReportsService;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.constraints.NotNull;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.validation.annotation.Validated;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.LocalDate;

@RestController
@Validated
@RequestMapping("/api/v1/reports")
@SecurityRequirement(name = "bearerAuth")
public class ReportsController {
    private final ReportsService reportsService;
    private final CurrentUserContext currentUserContext;

    public ReportsController(ReportsService reportsService, CurrentUserContext currentUserContext) {
        this.reportsService = reportsService;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping("/cash-flow")
    public ApiResponse<CashFlow> cashFlow(@RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE)
                                          LocalDate startDate,
                                          @RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE)
                                          LocalDate endDate) {
        return ApiResponse.ok("Cash flow report loaded", reportsService.cashFlow(ownerId(), startDate, endDate));
    }

    @GetMapping("/categories")
    public ApiResponse<CategoryReport> categories(
            @RequestParam String type,
            @RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate startDate,
            @RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate endDate,
            @RequestParam(required = false) String accountId) {
        return ApiResponse.ok("Category report loaded",
                reportsService.categories(ownerId(), type, startDate, endDate, accountId));
    }

    @GetMapping("/monthly")
    public ApiResponse<MonthlyReport> monthly(@RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE)
                                              LocalDate startDate,
                                              @RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE)
                                              LocalDate endDate) {
        return ApiResponse.ok("Monthly report loaded", reportsService.monthly(ownerId(), startDate, endDate));
    }

    @GetMapping("/accounts")
    public ApiResponse<AccountReport> accounts(@RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE)
                                               LocalDate startDate,
                                               @RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE)
                                               LocalDate endDate) {
        return ApiResponse.ok("Account report loaded", reportsService.accounts(ownerId(), startDate, endDate));
    }

    @GetMapping("/budgets")
    public ApiResponse<BudgetReport> budgets(
            @RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate startDate,
            @RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate endDate) {
        return ApiResponse.ok("Budget report loaded", reportsService.budgets(ownerId(), startDate, endDate));
    }

    @GetMapping("/loans")
    public ApiResponse<LoanReport> loans(
            @RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate startDate,
            @RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate endDate) {
        return ApiResponse.ok("Loan report loaded", reportsService.loans(ownerId(), startDate, endDate));
    }

    @GetMapping("/investments")
    public ApiResponse<InvestmentReport> investments() {
        return ApiResponse.ok("Investment report loaded", reportsService.investments(ownerId()));
    }

    @GetMapping("/goals")
    public ApiResponse<GoalReport> goals(
            @RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate startDate,
            @RequestParam @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate endDate) {
        return ApiResponse.ok("Goal report loaded", reportsService.goals(ownerId(), startDate, endDate));
    }

    private String ownerId() {
        return currentUserContext.requireCurrentPrincipalName();
    }
}
