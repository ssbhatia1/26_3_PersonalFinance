package com.personalfinance.features.networth.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.networth.dto.NetWorthDtos.NetWorthSummaryResponse;
import com.personalfinance.features.networth.service.NetWorthService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/net-worth")
@SecurityRequirement(name = "bearerAuth")
public class NetWorthController {
    private final NetWorthService netWorthService;
    private final CurrentUserContext currentUserContext;

    public NetWorthController(
            NetWorthService netWorthService,
            CurrentUserContext currentUserContext
    ) {
        this.netWorthService = netWorthService;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping
    @Operation(summary = "Compute currency-separated net worth from active accounts, investments, and loans")
    public ApiResponse<NetWorthSummaryResponse> summarize(
            @RequestParam(required = false) String currencyCode
    ) {
        String ownerId = currentUserContext.requireCurrentPrincipalName();
        return ApiResponse.ok("Net worth computed", netWorthService.summarize(ownerId, currencyCode));
    }
}
