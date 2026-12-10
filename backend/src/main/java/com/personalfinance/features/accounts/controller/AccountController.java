package com.personalfinance.features.accounts.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.features.accounts.dto.AccountRequestDto;
import com.personalfinance.features.accounts.dto.AccountResponseDto;
import com.personalfinance.features.accounts.service.AccountService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/v1/accounts")
@RequiredArgsConstructor
public class AccountController {

    private final AccountService accountService;

    @PostMapping
    public ResponseEntity<ApiResponse<AccountResponseDto>> create(
            @Valid @RequestBody AccountRequestDto request) {
        AccountResponseDto created = accountService.create(request);
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(ApiResponse.ok("Account created", created));
    }

    @GetMapping("/{id}")
    public ApiResponse<AccountResponseDto> getById(@PathVariable Long id) {
        return ApiResponse.ok("Account retrieved", accountService.getById(id));
    }

    @GetMapping
    public ApiResponse<List<AccountResponseDto>> getAll() {
        return ApiResponse.ok("Accounts retrieved", accountService.getAll());
    }

    @PutMapping("/{id}")
    public ApiResponse<AccountResponseDto> update(
            @PathVariable Long id,
            @Valid @RequestBody AccountRequestDto request) {
        return ApiResponse.ok("Account updated", accountService.update(id, request));
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<ApiResponse<Void>> delete(@PathVariable Long id) {
        accountService.delete(id);
        return ResponseEntity.ok(ApiResponse.ok("Account deleted", null));
    }
}
