package com.personalfinance.features.transactions.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.dto.TransactionResponse;
import com.personalfinance.features.transactions.dto.UpdateTransactionRequest;
import com.personalfinance.features.transactions.service.TransactionService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.format.annotation.DateTimeFormat;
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
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.LocalDate;
import java.util.List;

@RestController
@RequestMapping("/api/v1/transactions")
@SecurityRequirement(name = "bearerAuth")
public class TransactionController {
    private final TransactionService transactionService;
    private final CurrentUserContext currentUserContext;

    public TransactionController(TransactionService transactionService, CurrentUserContext currentUserContext) {
        this.transactionService = transactionService;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping
    @Operation(summary = "Create a transaction for the authenticated user")
    public ResponseEntity<ApiResponse<TransactionResponse>> create(@Valid @RequestBody CreateTransactionRequest request,
            @RequestHeader(value = "Idempotency-Key", required = false) String idempotencyKey) {
        String ownerId = currentUserContext.requireCurrentPrincipalName();
        TransactionResponse transaction = idempotencyKey == null
                ? transactionService.create(ownerId, request)
                : transactionService.create(ownerId, request, idempotencyKey);
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse.ok("Transaction created",
                transaction));
    }

    @GetMapping
    public ApiResponse<List<TransactionResponse>> list(
            @RequestParam(required = false) String type,
            @RequestParam(required = false) String accountId,
            @RequestParam(required = false) String categoryId,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate startDate,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate endDate,
            @RequestParam(required = false) String search,
            @RequestParam(required = false) Integer limit) {
        String ownerId = currentUserContext.requireCurrentPrincipalName();
        boolean hasFilters = type != null || accountId != null || categoryId != null
                || startDate != null || endDate != null || search != null || limit != null;
        return ApiResponse.ok("Transactions loaded",
                hasFilters
                        ? transactionService.listFiltered(ownerId, type, accountId, categoryId, startDate, endDate, search, limit)
                        : transactionService.list(ownerId));
    }

    @GetMapping("/{id}")
    public ApiResponse<TransactionResponse> get(@PathVariable String id) {
        return ApiResponse.ok("Transaction loaded",
                transactionService.get(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @PutMapping("/{id}")
    public ApiResponse<TransactionResponse> update(@PathVariable String id,
                                                    @Valid @RequestBody UpdateTransactionRequest request) {
        return ApiResponse.ok("Transaction updated",
                transactionService.update(currentUserContext.requireCurrentPrincipalName(), id, request));
    }

    @DeleteMapping("/{id}")
    public ApiResponse<Void> delete(@PathVariable String id) {
        transactionService.delete(currentUserContext.requireCurrentPrincipalName(), id);
        return ApiResponse.ok("Transaction deleted", null);
    }
}
