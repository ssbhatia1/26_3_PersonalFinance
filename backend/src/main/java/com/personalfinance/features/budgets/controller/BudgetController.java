package com.personalfinance.features.budgets.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.budgets.dto.BudgetResponse;
import com.personalfinance.features.budgets.dto.CreateBudgetRequest;
import com.personalfinance.features.budgets.dto.UpdateBudgetRequest;
import com.personalfinance.features.budgets.service.BudgetService;
import io.swagger.v3.oas.annotations.Operation;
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
@RequestMapping("/api/v1/budgets")
@SecurityRequirement(name = "bearerAuth")
public class BudgetController {
    private final BudgetService budgetService;
    private final CurrentUserContext currentUserContext;

    public BudgetController(BudgetService budgetService, CurrentUserContext currentUserContext) {
        this.budgetService = budgetService;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping
    @Operation(summary = "Create a budget for the authenticated user")
    public ResponseEntity<ApiResponse<BudgetResponse>> create(@Valid @RequestBody CreateBudgetRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse.ok("Budget created",
                budgetService.create(currentUserContext.requireCurrentPrincipalName(), request)));
    }

    @GetMapping
    public ApiResponse<List<BudgetResponse>> list() {
        return ApiResponse.ok("Budgets loaded", budgetService.list(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/{id}")
    public ApiResponse<BudgetResponse> get(@PathVariable String id) {
        return ApiResponse.ok("Budget loaded",
                budgetService.get(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @PutMapping("/{id}")
    public ApiResponse<BudgetResponse> update(@PathVariable String id,
                                               @Valid @RequestBody UpdateBudgetRequest request) {
        return ApiResponse.ok("Budget updated",
                budgetService.update(currentUserContext.requireCurrentPrincipalName(), id, request));
    }

    @DeleteMapping("/{id}")
    public ApiResponse<Void> delete(@PathVariable String id) {
        budgetService.delete(currentUserContext.requireCurrentPrincipalName(), id);
        return ApiResponse.ok("Budget deleted", null);
    }

    @GetMapping("/{id}/summary")
    public ApiResponse<BudgetResponse> summary(@PathVariable String id) {
        return ApiResponse.ok("Budget summary loaded",
                budgetService.summary(currentUserContext.requireCurrentPrincipalName(), id));
    }
}
