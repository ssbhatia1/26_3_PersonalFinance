package com.personalfinance.features.debtplanner.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.debtplanner.dto.DebtPlannerDtos.CurrencyDebtPlanResponse;
import com.personalfinance.features.debtplanner.dto.DebtPlannerDtos.SimulateDebtPayoffRequest;
import com.personalfinance.features.debtplanner.service.DebtPlannerService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Min;
import org.springframework.validation.annotation.Validated;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@Validated
@RestController
@RequestMapping("/api/v1/debt-planner")
@SecurityRequirement(name = "bearerAuth")
public class DebtPlannerController {
    private final DebtPlannerService service;
    private final CurrentUserContext currentUserContext;

    public DebtPlannerController(DebtPlannerService service, CurrentUserContext currentUserContext) {
        this.service = service;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping("/overview")
    @Operation(summary = "Consolidated multi-currency debt overview and default strategy comparison")
    public ApiResponse<List<CurrencyDebtPlanResponse>> overview(
            @RequestParam(defaultValue = "0") @Min(0) long extraMonthlyPaymentMinor) {
        String ownerId = currentUserContext.requireCurrentPrincipalName();
        return ApiResponse.ok("Debt optimization overview loaded",
                service.buildPlans(ownerId, extraMonthlyPaymentMinor));
    }

    @PostMapping("/simulate")
    @Operation(summary = "Simulate Avalanche vs Snowball debt payoff with hypothetical extra payment")
    public ApiResponse<List<CurrencyDebtPlanResponse>> simulate(
            @Valid @RequestBody SimulateDebtPayoffRequest request) {
        String ownerId = currentUserContext.requireCurrentPrincipalName();
        List<CurrencyDebtPlanResponse> plans = request.extraMonthlyPaymentMinorByCurrency() != null
                ? service.buildPlans(ownerId, request.extraMonthlyPaymentMinorByCurrency())
                : service.buildPlans(ownerId, request.extraMonthlyPaymentMinor() == null
                        ? 0L
                        : request.extraMonthlyPaymentMinor());
        return ApiResponse.ok("Debt optimization simulation completed", plans);
    }
}
