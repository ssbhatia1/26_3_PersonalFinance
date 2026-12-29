package com.personalfinance.features.support.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.support.dto.SupportDtos.CreateSupportRequest;
import com.personalfinance.features.support.dto.SupportDtos.DataIntegrityDiagnosticsResponse;
import com.personalfinance.features.support.dto.SupportDtos.SupportRequestResponse;
import com.personalfinance.features.support.dto.SupportDtos.UpdateSupportStatusRequest;
import com.personalfinance.features.support.service.SupportService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/v1/support")
@SecurityRequirement(name = "bearerAuth")
public class SupportController {
    private final SupportService service;
    private final CurrentUserContext currentUserContext;

    public SupportController(SupportService service, CurrentUserContext currentUserContext) {
        this.service = service;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping("/requests")
    @Operation(summary = "List support request drafts owned by the authenticated user")
    public ApiResponse<List<SupportRequestResponse>> listRequests() {
        return ApiResponse.ok("Support requests retrieved", service.listRequests(currentUserContext.requireCurrentPrincipalName()));
    }

    @PostMapping("/requests")
    public ApiResponse<SupportRequestResponse> createRequest(
            @Valid @RequestBody CreateSupportRequest request) {
        return ApiResponse.ok("Support request created", service.createRequest(currentUserContext.requireCurrentPrincipalName(), request));
    }

    @PatchMapping("/requests/{requestId}/status")
    public ApiResponse<SupportRequestResponse> updateStatus(
            @PathVariable String requestId,
            @Valid @RequestBody UpdateSupportStatusRequest request) {
        return ApiResponse.ok("Support request updated", service.updateStatus(
                currentUserContext.requireCurrentPrincipalName(), requestId, request.status()));
    }

    @DeleteMapping("/requests/{requestId}")
    public ApiResponse<Void> deleteRequest(@PathVariable String requestId) {
        service.deleteRequest(currentUserContext.requireCurrentPrincipalName(), requestId);
        return ApiResponse.ok("Support request deleted", null);
    }

    @GetMapping("/diagnostics/integrity")
    public ApiResponse<DataIntegrityDiagnosticsResponse> integrityDiagnostics() {
        return ApiResponse.ok("Sanitized diagnostics generated", service.buildDiagnostics(currentUserContext.requireCurrentPrincipalName()));
    }
}
