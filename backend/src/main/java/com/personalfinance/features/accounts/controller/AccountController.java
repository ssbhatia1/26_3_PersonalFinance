package com.personalfinance.features.accounts.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.accounts.dto.AccountAdjustmentResponse;
import com.personalfinance.features.accounts.dto.AccountPageResponse;
import com.personalfinance.features.accounts.dto.AccountReconciliationResponse;
import com.personalfinance.features.accounts.dto.AccountResponse;
import com.personalfinance.features.accounts.dto.AccountTypeInfo;
import com.personalfinance.features.accounts.dto.AdjustAccountBalanceRequest;
import com.personalfinance.features.accounts.dto.CreateAccountRequest;
import com.personalfinance.features.accounts.dto.PatchAccountRequest;
import com.personalfinance.features.accounts.dto.UpdateAccountRequest;
import com.personalfinance.features.accounts.dto.UpdateAccountStatusRequest;
import com.personalfinance.features.accounts.service.AccountAdjustmentService;
import com.personalfinance.features.accounts.service.AccountService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/v1/accounts")
@SecurityRequirement(name = "bearerAuth")
public class AccountController {
    private final AccountService accountService;
    private final AccountAdjustmentService adjustmentService;
    private final CurrentUserContext currentUserContext;

    public AccountController(
            AccountService accountService,
            AccountAdjustmentService adjustmentService,
            CurrentUserContext currentUserContext) {
        this.accountService = accountService;
        this.adjustmentService = adjustmentService;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping("/types")
    @Operation(summary = "List supported canonical account types and metadata")
    public ApiResponse<List<AccountTypeInfo>> types() {
        return ApiResponse.ok("Account types loaded", accountService.supportedTypes());
    }

    @PostMapping
    @Operation(summary = "Create an account for the authenticated user")
    public ResponseEntity<ApiResponse<AccountResponse>> create(
            @Valid @RequestBody CreateAccountRequest request,
            @RequestHeader(value = "Idempotency-Key", required = false) String idempotencyKey) {
        String ownerId = currentUserContext.requireCurrentPrincipalName();
        AccountResponse account = idempotencyKey == null
                ? accountService.create(ownerId, request)
                : accountService.create(ownerId, request, idempotencyKey);
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse.ok("Account created", account));
    }

    @GetMapping
    @Operation(summary = "List active (non-deleted) accounts owned by the authenticated user with optional filters")
    public ApiResponse<List<AccountResponse>> list(
            @RequestParam(required = false) String status,
            @RequestParam(required = false) String type,
            @RequestParam(required = false) String currencyCode,
            @RequestParam(required = false) String search) {
        return ApiResponse.ok(
                "Accounts loaded",
                accountService.list(
                        currentUserContext.requireCurrentPrincipalName(),
                        status,
                        type,
                        currencyCode,
                        search));
    }

    @GetMapping("/paged")
    @Operation(summary = "List active accounts paginated with optional filters")
    public ApiResponse<AccountPageResponse> listPaged(
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size,
            @RequestParam(required = false) String status,
            @RequestParam(required = false) String type,
            @RequestParam(required = false) String currencyCode,
            @RequestParam(required = false) String search) {
        return ApiResponse.ok(
                "Accounts page loaded",
                accountService.listPaged(
                        currentUserContext.requireCurrentPrincipalName(),
                        page,
                        size,
                        status,
                        type,
                        currencyCode,
                        search));
    }

    @GetMapping("/{id}")
    @Operation(summary = "Get a non-deleted account owned by the authenticated user")
    public ApiResponse<AccountResponse> get(@PathVariable String id) {
        return ApiResponse.ok(
                "Account loaded",
                accountService.get(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @PutMapping("/{id}")
    @Operation(summary = "Update account metadata without changing balances or currency")
    public ApiResponse<AccountResponse> update(
            @PathVariable String id,
            @Valid @RequestBody UpdateAccountRequest request) {
        return ApiResponse.ok(
                "Account updated",
                accountService.update(currentUserContext.requireCurrentPrincipalName(), id, request));
    }

    @PatchMapping("/{id}")
    @Operation(summary = "Partially update account metadata without changing balances or currency")
    public ApiResponse<AccountResponse> patch(
            @PathVariable String id,
            @Valid @RequestBody PatchAccountRequest request) {
        return ApiResponse.ok(
                "Account updated",
                accountService.patch(currentUserContext.requireCurrentPrincipalName(), id, request));
    }

    @PatchMapping("/{id}/status")
    @Operation(summary = "Change account lifecycle status (active, frozen, or closed/archived)")
    public ApiResponse<AccountResponse> updateStatus(
            @PathVariable String id,
            @Valid @RequestBody UpdateAccountStatusRequest request) {
        return ApiResponse.ok(
                "Account status updated",
                accountService.updateStatus(
                        currentUserContext.requireCurrentPrincipalName(), id, request.status()));
    }

    @DeleteMapping("/{id}")
    @Operation(summary = "Soft-delete an unreferenced account owned by the authenticated user")
    public ApiResponse<Void> delete(@PathVariable String id) {
        accountService.delete(currentUserContext.requireCurrentPrincipalName(), id);
        return ApiResponse.ok("Account deleted", null);
    }

    @PostMapping("/{id}/adjustments")
    @Operation(summary = "Adjust account balance atomically with ledger and adjustment history")
    public ResponseEntity<ApiResponse<AccountAdjustmentResponse>> adjustBalance(
            @PathVariable String id,
            @Valid @RequestBody AdjustAccountBalanceRequest request,
            @RequestHeader(value = "Idempotency-Key", required = false) String idempotencyKey) {
        AccountAdjustmentResponse response = adjustmentService.adjustBalance(
                currentUserContext.requireCurrentPrincipalName(), id, request, idempotencyKey);
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(ApiResponse.ok("Account balance adjusted", response));
    }

    @GetMapping("/{id}/adjustments")
    @Operation(summary = "List balance adjustments recorded for an owned account")
    public ApiResponse<List<AccountAdjustmentResponse>> listAdjustments(@PathVariable String id) {
        return ApiResponse.ok(
                "Account adjustments loaded",
                adjustmentService.listAdjustments(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @GetMapping("/{id}/reconciliation")
    @Operation(summary = "Reconcile stored account balance against opening balance and ledger transactions")
    public ApiResponse<AccountReconciliationResponse> reconcile(@PathVariable String id) {
        return ApiResponse.ok(
                "Account reconciliation loaded",
                adjustmentService.reconcile(currentUserContext.requireCurrentPrincipalName(), id));
    }
}
