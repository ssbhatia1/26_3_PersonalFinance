package com.personalfinance.features.forecasting.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.forecasting.dto.ForecastDtos.CashFlowProjection;
import com.personalfinance.features.forecasting.service.ForecastingService;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;

@RestController
@RequestMapping("/api/v1/forecasting")
@SecurityRequirement(name = "bearerAuth")
public class ForecastingController {
    private final ForecastingService service;
    private final CurrentUserContext currentUserContext;

    public ForecastingController(ForecastingService service, CurrentUserContext currentUserContext) {
        this.service = service;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping("/runway")
    public ApiResponse<CashFlowProjection> runway(
            @RequestParam(required = false)
            @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate asOfDate) {
        LocalDate asOf = asOfDate == null ? LocalDate.now() : asOfDate;
        return ApiResponse.ok("Forecast loaded",
                service.runway(currentUserContext.requireCurrentPrincipalName(), asOf));
    }
}
