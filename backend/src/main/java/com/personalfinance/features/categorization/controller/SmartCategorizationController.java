package com.personalfinance.features.categorization.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.categorization.dto.CategorizationDtos.SuggestRequest;
import com.personalfinance.features.categorization.dto.CategorizationDtos.SuggestResponse;
import com.personalfinance.features.categorization.service.SmartCategorizationService;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1/categorization")
@SecurityRequirement(name = "bearerAuth")
public class SmartCategorizationController {
    private final SmartCategorizationService service;
    private final CurrentUserContext currentUserContext;

    public SmartCategorizationController(SmartCategorizationService service,
                                         CurrentUserContext currentUserContext) {
        this.service = service;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping("/suggest")
    public ApiResponse<SuggestResponse> suggest(@Valid @RequestBody SuggestRequest request) {
        return ApiResponse.ok("Category suggestions loaded",
                service.suggest(currentUserContext.requireCurrentPrincipalName(), request));
    }
}
