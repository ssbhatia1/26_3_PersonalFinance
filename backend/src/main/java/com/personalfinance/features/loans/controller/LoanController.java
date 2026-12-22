package com.personalfinance.features.loans.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.loans.dto.CreateLoanRequest;
import com.personalfinance.features.loans.dto.LoanResponse;
import com.personalfinance.features.loans.dto.LoanSummaryResponse;
import com.personalfinance.features.loans.dto.UpdateLoanRequest;
import com.personalfinance.features.loans.service.LoanService;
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
@RequestMapping("/api/v1/loans")
@SecurityRequirement(name = "bearerAuth")
public class LoanController {
    private final LoanService loanService;
    private final CurrentUserContext currentUserContext;

    public LoanController(LoanService loanService, CurrentUserContext currentUserContext) {
        this.loanService = loanService;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping
    @Operation(summary = "Create a loan for the authenticated user")
    public ResponseEntity<ApiResponse<LoanResponse>> create(@Valid @RequestBody CreateLoanRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse.ok("Loan created",
                loanService.create(currentUserContext.requireCurrentPrincipalName(), request)));
    }

    @GetMapping
    public ApiResponse<List<LoanResponse>> list() {
        return ApiResponse.ok("Loans loaded", loanService.list(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/{id}")
    public ApiResponse<LoanResponse> get(@PathVariable String id) {
        return ApiResponse.ok("Loan loaded", loanService.get(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @PutMapping("/{id}")
    public ApiResponse<LoanResponse> update(@PathVariable String id,
                                             @Valid @RequestBody UpdateLoanRequest request) {
        return ApiResponse.ok("Loan updated",
                loanService.update(currentUserContext.requireCurrentPrincipalName(), id, request));
    }

    @DeleteMapping("/{id}")
    public ApiResponse<Void> delete(@PathVariable String id) {
        loanService.delete(currentUserContext.requireCurrentPrincipalName(), id);
        return ApiResponse.ok("Loan deleted", null);
    }

    @GetMapping("/{id}/summary")
    public ApiResponse<LoanSummaryResponse> summary(@PathVariable String id) {
        return ApiResponse.ok("Loan summary loaded",
                loanService.summary(currentUserContext.requireCurrentPrincipalName(), id));
    }
}
