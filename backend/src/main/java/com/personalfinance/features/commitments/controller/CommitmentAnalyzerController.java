package com.personalfinance.features.commitments.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.commitments.dto.CommitmentDtos.CommitmentAnalysisResponse;
import com.personalfinance.features.commitments.service.CommitmentAnalyzerService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.Set;

@RestController
@RequestMapping("/api/v1/commitments")
@SecurityRequirement(name = "bearerAuth")
public class CommitmentAnalyzerController {
    private final CommitmentAnalyzerService commitmentAnalyzerService;
    private final CurrentUserContext currentUserContext;

    public CommitmentAnalyzerController(
            CommitmentAnalyzerService commitmentAnalyzerService,
            CurrentUserContext currentUserContext
    ) {
        this.commitmentAnalyzerService = commitmentAnalyzerService;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping("/analysis")
    @Operation(summary = "Analyze recurring subscriptions and financial commitments without modifying ledger entries")
    public ApiResponse<CommitmentAnalysisResponse> analyze(
            @RequestParam(value = "dismissed", required = false) Set<String> dismissedKeys
    ) {
        String ownerId = currentUserContext.requireCurrentPrincipalName();
        return ApiResponse.ok(
                "Commitment analysis generated",
                commitmentAnalyzerService.analyze(ownerId, dismissedKeys)
        );
    }
}
