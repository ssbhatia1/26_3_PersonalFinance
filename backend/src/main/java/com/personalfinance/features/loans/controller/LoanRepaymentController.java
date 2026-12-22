package com.personalfinance.features.loans.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.loans.dto.CreateLoanRepaymentRequest;
import com.personalfinance.features.loans.dto.LoanRepaymentResponse;
import com.personalfinance.features.loans.dto.LoanRepaymentSummaryResponse;
import com.personalfinance.features.loans.dto.UpdateLoanRepaymentRequest;
import com.personalfinance.features.loans.service.LoanRepaymentService;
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
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/v1/loans/{loanId}/repayments")
@SecurityRequirement(name = "bearerAuth")
public class LoanRepaymentController {
    private final LoanRepaymentService service;
    private final CurrentUserContext currentUserContext;

    public LoanRepaymentController(LoanRepaymentService service, CurrentUserContext currentUserContext) {
        this.service = service;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping
    public ResponseEntity<ApiResponse<LoanRepaymentResponse>> create(@PathVariable String loanId,
            @RequestHeader("X-Idempotency-Key") String idempotencyKey,
            @Valid @RequestBody CreateLoanRepaymentRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse.ok("Loan repayment recorded",
                service.create(currentUserContext.requireCurrentPrincipalName(), loanId, idempotencyKey, request)));
    }

    @GetMapping
    public ApiResponse<List<LoanRepaymentResponse>> list(@PathVariable String loanId) {
        return ApiResponse.ok("Loan repayments loaded",
                service.list(currentUserContext.requireCurrentPrincipalName(), loanId));
    }

    @GetMapping("/summary")
    public ApiResponse<LoanRepaymentSummaryResponse> summary(@PathVariable String loanId) {
        return ApiResponse.ok("Loan repayment summary loaded",
                service.summary(currentUserContext.requireCurrentPrincipalName(), loanId));
    }

    @GetMapping("/{repaymentId}")
    public ApiResponse<LoanRepaymentResponse> get(@PathVariable String loanId, @PathVariable String repaymentId) {
        return ApiResponse.ok("Loan repayment loaded",
                service.get(currentUserContext.requireCurrentPrincipalName(), loanId, repaymentId));
    }

    @PutMapping("/{repaymentId}")
    public ApiResponse<LoanRepaymentResponse> update(@PathVariable String loanId, @PathVariable String repaymentId,
            @Valid @RequestBody UpdateLoanRepaymentRequest request) {
        return ApiResponse.ok("Loan repayment updated",
                service.update(currentUserContext.requireCurrentPrincipalName(), loanId, repaymentId, request));
    }

    @DeleteMapping("/{repaymentId}")
    public ApiResponse<LoanRepaymentResponse> cancel(@PathVariable String loanId, @PathVariable String repaymentId) {
        return ApiResponse.ok("Loan repayment reversed",
                service.cancel(currentUserContext.requireCurrentPrincipalName(), loanId, repaymentId));
    }
}
