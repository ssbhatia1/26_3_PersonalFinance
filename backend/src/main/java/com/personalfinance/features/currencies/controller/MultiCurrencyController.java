package com.personalfinance.features.currencies.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.currencies.dto.MultiCurrencyDtos.ConvertAmountRequest;
import com.personalfinance.features.currencies.dto.MultiCurrencyDtos.ConvertedAmountResponse;
import com.personalfinance.features.currencies.dto.MultiCurrencyDtos.ExchangeRateResponse;
import com.personalfinance.features.currencies.dto.MultiCurrencyDtos.UpsertExchangeRateRequest;
import com.personalfinance.features.currencies.service.MultiCurrencyService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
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
@RequestMapping("/api/v1/currencies")
@SecurityRequirement(name = "bearerAuth")
public class MultiCurrencyController {
    private final MultiCurrencyService multiCurrencyService;
    private final CurrentUserContext currentUserContext;

    public MultiCurrencyController(
            MultiCurrencyService multiCurrencyService,
            CurrentUserContext currentUserContext
    ) {
        this.multiCurrencyService = multiCurrencyService;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping("/rates")
    @Operation(summary = "List recorded exchange rates for the authenticated user")
    public ApiResponse<List<ExchangeRateResponse>> listRates() {
        String ownerId = currentUserContext.requireCurrentPrincipalName();
        return ApiResponse.ok("Exchange rates loaded", multiCurrencyService.listRates(ownerId));
    }

    @PutMapping("/rates")
    @Operation(summary = "Create or update an explicit exchange rate with source and timestamp")
    public ApiResponse<ExchangeRateResponse> upsertRate(
            @Valid @RequestBody UpsertExchangeRateRequest request
    ) {
        String ownerId = currentUserContext.requireCurrentPrincipalName();
        return ApiResponse.ok("Exchange rate saved", multiCurrencyService.upsertRate(ownerId, request));
    }

    @DeleteMapping("/rates/{id}")
    @Operation(summary = "Delete a recorded exchange rate owned by the authenticated user")
    public ApiResponse<Void> deleteRate(@PathVariable String id) {
        String ownerId = currentUserContext.requireCurrentPrincipalName();
        multiCurrencyService.deleteRate(ownerId, id);
        return ApiResponse.ok("Exchange rate deleted", null);
    }

    @PostMapping("/convert")
    @Operation(summary = "Convert an amount using a recorded non-stale exchange rate")
    public ApiResponse<ConvertedAmountResponse> convert(
            @Valid @RequestBody ConvertAmountRequest request
    ) {
        String ownerId = currentUserContext.requireCurrentPrincipalName();
        return ApiResponse.ok("Amount converted", multiCurrencyService.convert(ownerId, request));
    }
}
