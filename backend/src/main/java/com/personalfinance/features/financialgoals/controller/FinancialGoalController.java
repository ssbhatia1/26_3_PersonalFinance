package com.personalfinance.features.financialgoals.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.financialgoals.dto.CreateFinancialGoalRequest;
import com.personalfinance.features.financialgoals.dto.FinancialGoalResponse;
import com.personalfinance.features.financialgoals.dto.FinancialGoalSummaryResponse;
import com.personalfinance.features.financialgoals.dto.UpdateFinancialGoalRequest;
import com.personalfinance.features.financialgoals.service.FinancialGoalService;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/v1/financial-goals")
@SecurityRequirement(name = "bearerAuth")
public class FinancialGoalController {
    private final FinancialGoalService financialGoalService;
    private final CurrentUserContext currentUserContext;

    public FinancialGoalController(FinancialGoalService financialGoalService, CurrentUserContext currentUserContext) {
        this.financialGoalService = financialGoalService;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping
    public ResponseEntity<ApiResponse<FinancialGoalResponse>> create(
            @Valid @RequestBody CreateFinancialGoalRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse.ok("Financial goal created",
                financialGoalService.create(currentUserContext.requireCurrentPrincipalName(), request)));
    }

    @GetMapping
    public ApiResponse<List<FinancialGoalResponse>> list() {
        return ApiResponse.ok("Financial goals loaded",
                financialGoalService.list(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/summary")
    public ApiResponse<FinancialGoalSummaryResponse> summary() {
        return ApiResponse.ok("Financial goals summary loaded",
                financialGoalService.summary(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/{id}")
    public ApiResponse<FinancialGoalResponse> get(@PathVariable String id) {
        return ApiResponse.ok("Financial goal loaded",
                financialGoalService.get(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @PutMapping("/{id}")
    public ApiResponse<FinancialGoalResponse> update(@PathVariable String id,
            @Valid @RequestBody UpdateFinancialGoalRequest request) {
        return ApiResponse.ok("Financial goal updated",
                financialGoalService.update(currentUserContext.requireCurrentPrincipalName(), id, request));
    }

    @DeleteMapping("/{id}")
    public ApiResponse<Void> delete(@PathVariable String id) {
        financialGoalService.delete(currentUserContext.requireCurrentPrincipalName(), id);
        return ApiResponse.ok("Financial goal deleted", null);
    }
}
