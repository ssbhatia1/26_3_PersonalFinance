package com.personalfinance.features.investments.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.investments.dto.CreateInvestmentRequest;
import com.personalfinance.features.investments.dto.InvestmentResponse;
import com.personalfinance.features.investments.dto.InvestmentSummaryResponse;
import com.personalfinance.features.investments.dto.UpdateInvestmentRequest;
import com.personalfinance.features.investments.service.InvestmentService;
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
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/v1/investments")
@SecurityRequirement(name = "bearerAuth")
public class InvestmentController {
    private final InvestmentService investmentService;
    private final CurrentUserContext currentUserContext;

    public InvestmentController(InvestmentService investmentService, CurrentUserContext currentUserContext) {
        this.investmentService = investmentService;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping
    public ResponseEntity<ApiResponse<InvestmentResponse>> create(@Valid @RequestBody CreateInvestmentRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse.ok("Investment created",
                investmentService.create(currentUserContext.requireCurrentPrincipalName(), request)));
    }

    @GetMapping
    public ApiResponse<List<InvestmentResponse>> list(@RequestParam(required = false) String type,
                                                       @RequestParam(required = false) String status) {
        return ApiResponse.ok("Investments loaded", investmentService.list(
                currentUserContext.requireCurrentPrincipalName(), type, status));
    }

    @GetMapping("/summary")
    public ApiResponse<InvestmentSummaryResponse> summary() {
        return ApiResponse.ok("Investment portfolio summary loaded",
                investmentService.summary(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/{id}")
    public ApiResponse<InvestmentResponse> get(@PathVariable String id) {
        return ApiResponse.ok("Investment loaded", investmentService.get(
                currentUserContext.requireCurrentPrincipalName(), id));
    }

    @PutMapping("/{id}")
    public ApiResponse<InvestmentResponse> update(@PathVariable String id,
            @Valid @RequestBody UpdateInvestmentRequest request) {
        return ApiResponse.ok("Investment updated", investmentService.update(
                currentUserContext.requireCurrentPrincipalName(), id, request));
    }

    @DeleteMapping("/{id}")
    public ApiResponse<Void> delete(@PathVariable String id) {
        investmentService.delete(currentUserContext.requireCurrentPrincipalName(), id);
        return ApiResponse.ok("Investment deleted", null);
    }
}
