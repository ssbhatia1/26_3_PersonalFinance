package com.personalfinance.features.statements.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.statements.dto.StatementDtos.BatchResponse;
import com.personalfinance.features.statements.dto.StatementDtos.ConfirmRequest;
import com.personalfinance.features.statements.dto.StatementDtos.StageBatchRequest;
import com.personalfinance.features.statements.dto.StatementDtos.StagingResponse;
import com.personalfinance.features.statements.service.StatementImportService;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/v1/statements")
@SecurityRequirement(name = "bearerAuth")
public class StatementImportController {
    private final StatementImportService service;
    private final CurrentUserContext currentUserContext;

    public StatementImportController(StatementImportService service, CurrentUserContext currentUserContext) {
        this.service = service;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping("/batches")
    public ApiResponse<BatchResponse> stage(@Valid @RequestBody StageBatchRequest request) {
        return ApiResponse.ok("Statement staged", service.stage(ownerId(), request));
    }

    @GetMapping("/batches/{batchId}")
    public ApiResponse<BatchResponse> get(@PathVariable String batchId) {
        return ApiResponse.ok("Statement batch loaded", service.getBatch(ownerId(), batchId));
    }

    @GetMapping("/batches/{batchId}/rows")
    public ApiResponse<List<StagingResponse>> rows(@PathVariable String batchId) {
        return ApiResponse.ok("Statement rows loaded", service.listRows(ownerId(), batchId));
    }

    @PostMapping("/batches/{batchId}/confirm")
    public ApiResponse<BatchResponse> confirm(@PathVariable String batchId,
                                               @Valid @RequestBody ConfirmRequest request) {
        return ApiResponse.ok("Statement reconciliation confirmed",
                service.confirm(ownerId(), batchId, request));
    }

    private String ownerId() {
        return currentUserContext.requireCurrentPrincipalName();
    }
}
