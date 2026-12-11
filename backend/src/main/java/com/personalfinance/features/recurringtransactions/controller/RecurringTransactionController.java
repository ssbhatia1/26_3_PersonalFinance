package com.personalfinance.features.recurringtransactions.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.recurringtransactions.dto.CreateRecurringTransactionRequest;
import com.personalfinance.features.recurringtransactions.dto.ExecuteRecurringRequest;
import com.personalfinance.features.recurringtransactions.dto.RecurringExecutionResponse;
import com.personalfinance.features.recurringtransactions.dto.RecurringTransactionResponse;
import com.personalfinance.features.recurringtransactions.dto.UpdateRecurringTransactionRequest;
import com.personalfinance.features.recurringtransactions.service.RecurringTransactionService;
import io.swagger.v3.oas.annotations.Operation;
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
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/v1/recurring-transactions")
@SecurityRequirement(name = "bearerAuth")
public class RecurringTransactionController {
    private final RecurringTransactionService service;
    private final CurrentUserContext currentUserContext;

    public RecurringTransactionController(RecurringTransactionService service, CurrentUserContext currentUserContext) {
        this.service = service;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping
    @Operation(summary = "Create a recurring transaction schedule")
    public ResponseEntity<ApiResponse<RecurringTransactionResponse>> create(
            @Valid @RequestBody CreateRecurringTransactionRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse.ok("Recurring schedule created",
                service.create(currentUserContext.requireCurrentPrincipalName(), request)));
    }

    @GetMapping
    public ApiResponse<List<RecurringTransactionResponse>> list() {
        return ApiResponse.ok("Recurring schedules loaded",
                service.list(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/{id}")
    public ApiResponse<RecurringTransactionResponse> get(@PathVariable String id) {
        return ApiResponse.ok("Recurring schedule loaded",
                service.get(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @PutMapping("/{id}")
    public ApiResponse<RecurringTransactionResponse> update(@PathVariable String id,
            @Valid @RequestBody UpdateRecurringTransactionRequest request) {
        return ApiResponse.ok("Recurring schedule updated",
                service.update(currentUserContext.requireCurrentPrincipalName(), id, request));
    }

    @PostMapping("/{id}/pause")
    public ApiResponse<RecurringTransactionResponse> pause(@PathVariable String id) {
        return ApiResponse.ok("Recurring schedule paused",
                service.pause(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @PostMapping("/{id}/resume")
    public ApiResponse<RecurringTransactionResponse> resume(@PathVariable String id) {
        return ApiResponse.ok("Recurring schedule resumed",
                service.resume(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @PostMapping("/{id}/process-due")
    public ApiResponse<RecurringExecutionResponse> processDue(@PathVariable String id,
            @Valid @RequestBody(required = false) ExecuteRecurringRequest request) {
        return ApiResponse.ok("Due recurring schedule processed",
                service.processDue(currentUserContext.requireCurrentPrincipalName(), id, request));
    }

    @DeleteMapping("/{id}")
    public ApiResponse<Void> cancel(@PathVariable String id) {
        service.cancel(currentUserContext.requireCurrentPrincipalName(), id);
        return ApiResponse.ok("Recurring schedule cancelled", null);
    }
}
