package com.personalfinance.features.automation.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

import java.time.Instant;
import java.util.Map;

public final class AutomationDtos {
    private AutomationDtos() { }

    public record CreateRuleRequest(
            @NotBlank @Size(max = 120) String name,
            @NotBlank
            @Pattern(regexp = "transaction_created|budget_threshold|bill_due",
                    message = "Invalid trigger type")
            String triggerType,
            Map<String, Object> condition,
            @NotBlank
            @Pattern(regexp = "assign_category|create_notification|append_note",
                    message = "Invalid action type")
            String actionType,
            Map<String, Object> action,
            Integer priority,
            Boolean enabled
    ) { }

    public record ToggleRuleRequest(boolean enabled) { }

    public record AutomationRuleResponse(
            String id,
            String name,
            String triggerType,
            String conditionJson,
            String actionType,
            String actionJson,
            int priority,
            boolean enabled,
            Instant createdAt,
            Instant updatedAt
    ) { }

    public record AutomationExecutionResponse(
            String id,
            String ruleId,
            String targetEntityType,
            String targetEntityId,
            String dedupKey,
            String status,
            String summary,
            String errorMessage,
            Instant executedAt
    ) { }

    public record AutomationRunSummaryResponse(
            int evaluatedRules,
            int succeededCount,
            int skippedCount,
            int failedCount
    ) { }
}
