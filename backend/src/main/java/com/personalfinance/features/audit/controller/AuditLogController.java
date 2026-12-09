package com.personalfinance.features.audit.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.audit.dto.AuditLogResponse;
import com.personalfinance.features.audit.service.AuditLogQueryService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import org.springframework.validation.annotation.Validated;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@Validated
@RestController
@RequestMapping("/api/v1/audit")
@SecurityRequirement(name = "bearerAuth")
public class AuditLogController {
    private final AuditLogQueryService queryService;
    private final CurrentUserContext currentUserContext;

    public AuditLogController(AuditLogQueryService queryService, CurrentUserContext currentUserContext) {
        this.queryService = queryService;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping
    @Operation(summary = "List the authenticated user's audit events")
    public ApiResponse<List<AuditLogResponse>> list(
            @RequestParam(defaultValue = "0") @Min(0) int page,
            @RequestParam(defaultValue = "20") @Min(1) @Max(100) int size) {
        return ApiResponse.ok("Audit events loaded",
                queryService.list(currentUserContext.requireCurrentPrincipalName(), page, size));
    }
}
