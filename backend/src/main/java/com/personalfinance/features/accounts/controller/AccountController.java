package com.personalfinance.features.accounts.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.accounts.dto.AccountResponse;
import com.personalfinance.features.accounts.dto.CreateAccountRequest;
import com.personalfinance.features.accounts.dto.UpdateAccountRequest;
import com.personalfinance.features.accounts.service.AccountService;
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
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/v1/accounts")
@SecurityRequirement(name = "bearerAuth")
public class AccountController {
    private final AccountService accountService;
    private final CurrentUserContext currentUserContext;

    public AccountController(AccountService accountService, CurrentUserContext currentUserContext) {
        this.accountService = accountService;
        this.currentUserContext = currentUserContext;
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
    @Operation(summary = "List the authenticated user's active accounts")
    public ApiResponse<List<AccountResponse>> list() {
        return ApiResponse.ok(
                "Accounts loaded",
                accountService.list(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/{id}")
    @Operation(summary = "Get an active account owned by the authenticated user")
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

    @DeleteMapping("/{id}")
    @Operation(summary = "Soft-delete an account owned by the authenticated user")
    public ApiResponse<Void> delete(@PathVariable String id) {
        accountService.delete(currentUserContext.requireCurrentPrincipalName(), id);
        return ApiResponse.ok("Account deleted", null);
    }
}
