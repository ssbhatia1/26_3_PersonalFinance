package com.personalfinance.features.automation.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.automation.dto.AutomationDtos.AutomationExecutionResponse;
import com.personalfinance.features.automation.dto.AutomationDtos.AutomationRuleResponse;
import com.personalfinance.features.automation.dto.AutomationDtos.AutomationRunSummaryResponse;
import com.personalfinance.features.automation.dto.AutomationDtos.CreateRuleRequest;
import com.personalfinance.features.automation.dto.AutomationDtos.ToggleRuleRequest;
import com.personalfinance.features.automation.service.AutomationRuleService;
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
@RequestMapping("/api/v1/automation-rules")
public class AutomationRuleController {
    private final AutomationRuleService service;
    private final CurrentUserContext currentUserContext;

    public AutomationRuleController(AutomationRuleService service, CurrentUserContext currentUserContext) {
        this.service = service;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping
    public ApiResponse<List<AutomationRuleResponse>> listRules() {
        return ApiResponse.ok("Automation rules retrieved", service.listRules(currentUserContext.requireCurrentPrincipalName()));
    }

    @PostMapping
    public ApiResponse<AutomationRuleResponse> createRule(@Valid @RequestBody CreateRuleRequest request) {
        return ApiResponse.ok("Automation rule created", service.createRule(currentUserContext.requireCurrentPrincipalName(), request));
    }

    @PatchMapping("/{ruleId}/enabled")
    public ApiResponse<AutomationRuleResponse> toggleRule(
            @PathVariable String ruleId,
            @RequestBody ToggleRuleRequest request) {
        return ApiResponse.ok("Automation rule updated", service.toggleRule(currentUserContext.requireCurrentPrincipalName(), ruleId, request.enabled()));
    }

    @DeleteMapping("/{ruleId}")
    public ApiResponse<Void> deleteRule(@PathVariable String ruleId) {
        service.deleteRule(currentUserContext.requireCurrentPrincipalName(), ruleId);
        return ApiResponse.ok("Automation rule deleted", null);
    }

    @PostMapping("/evaluate")
    public ApiResponse<AutomationRunSummaryResponse> evaluateNow() {
        return ApiResponse.ok("Automation rules evaluated", service.evaluateRulesNow(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/executions")
    public ApiResponse<List<AutomationExecutionResponse>> listExecutions() {
        return ApiResponse.ok("Automation executions retrieved", service.listExecutions(currentUserContext.requireCurrentPrincipalName()));
    }
}
