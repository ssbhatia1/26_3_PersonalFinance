package com.personalfinance.features.automation.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.automation.dto.AutomationDtos.AutomationExecutionResponse;
import com.personalfinance.features.automation.dto.AutomationDtos.AutomationRuleResponse;
import com.personalfinance.features.automation.dto.AutomationDtos.AutomationRunSummaryResponse;
import com.personalfinance.features.automation.dto.AutomationDtos.CreateRuleRequest;
import com.personalfinance.features.automation.entity.AutomationRuleEntity;
import com.personalfinance.features.automation.entity.AutomationRuleExecutionEntity;
import com.personalfinance.features.automation.repository.AutomationRuleExecutionRepository;
import com.personalfinance.features.automation.repository.AutomationRuleRepository;
import com.personalfinance.features.budgets.entity.BudgetEntity;
import com.personalfinance.features.budgets.repository.BudgetRepository;
import com.personalfinance.features.budgets.repository.BudgetSpendRow;
import com.personalfinance.features.categories.repository.CategoryRepository;
import com.personalfinance.features.notifications.entity.NotificationType;
import com.personalfinance.features.notifications.service.NotificationService;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.UUID;

@Service
public class AutomationRuleService {
    private static final TypeReference<Map<String, Object>> MAP_TYPE = new TypeReference<>() { };

    private final AutomationRuleRepository ruleRepository;
    private final AutomationRuleExecutionRepository executionRepository;
    private final BudgetRepository budgetRepository;
    private final TransactionRepository transactionRepository;
    private final CategoryRepository categoryRepository;
    private final NotificationService notificationService;
    private final ObjectMapper objectMapper;

    public AutomationRuleService(
            AutomationRuleRepository ruleRepository,
            AutomationRuleExecutionRepository executionRepository,
            BudgetRepository budgetRepository,
            TransactionRepository transactionRepository,
            CategoryRepository categoryRepository,
            NotificationService notificationService,
            ObjectMapper objectMapper) {
        this.ruleRepository = ruleRepository;
        this.executionRepository = executionRepository;
        this.budgetRepository = budgetRepository;
        this.transactionRepository = transactionRepository;
        this.categoryRepository = categoryRepository;
        this.notificationService = notificationService;
        this.objectMapper = objectMapper;
    }

    @Transactional(readOnly = true)
    public List<AutomationRuleResponse> listRules(String ownerId) {
        return ruleRepository.findAllByOwnerIdOrderByPriorityAscCreatedAtAsc(ownerId).stream()
                .map(AutomationRuleService::toResponse)
                .toList();
    }

    @Transactional
    public AutomationRuleResponse createRule(String ownerId, CreateRuleRequest request) {
        String name = request.name().trim();
        if (name.isEmpty()) {
            throw new IllegalArgumentException("Rule name is required");
        }
        Map<String, Object> condition = request.condition() == null ? Map.of() : request.condition();
        Map<String, Object> action = request.action() == null ? Map.of() : request.action();
        validateRule(request.triggerType(), condition, request.actionType(), action, ownerId);

        int priority = request.priority() == null ? 100 : request.priority();
        boolean enabled = request.enabled() == null || request.enabled();

        AutomationRuleEntity entity = new AutomationRuleEntity(
                UUID.randomUUID().toString(),
                ownerId,
                name,
                request.triggerType(),
                toJson(condition),
                request.actionType(),
                toJson(action),
                priority,
                enabled);
        return toResponse(ruleRepository.save(entity));
    }

    @Transactional
    public AutomationRuleResponse toggleRule(String ownerId, String ruleId, boolean enabled) {
        AutomationRuleEntity entity = ruleRepository.findByIdAndOwnerId(ruleId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Automation rule not found"));
        entity.setEnabled(enabled);
        return toResponse(ruleRepository.save(entity));
    }

    @Transactional
    public void deleteRule(String ownerId, String ruleId) {
        AutomationRuleEntity entity = ruleRepository.findByIdAndOwnerId(ruleId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Automation rule not found"));
        ruleRepository.delete(entity);
    }

    @Transactional(readOnly = true)
    public List<AutomationExecutionResponse> listExecutions(String ownerId) {
        return executionRepository.findTop100ByOwnerIdOrderByExecutedAtDesc(ownerId).stream()
                .map(e -> new AutomationExecutionResponse(
                        e.getId(), e.getRuleId(), e.getTargetEntityType(), e.getTargetEntityId(),
                        e.getDedupKey(), e.getStatus(), e.getSummary(), e.getErrorMessage(), e.getExecutedAt()))
                .toList();
    }

    @Transactional
    public AutomationRunSummaryResponse evaluateRulesNow(String ownerId) {
        List<AutomationRuleEntity> rules =
                ruleRepository.findAllByOwnerIdAndEnabledTrueOrderByPriorityAscCreatedAtAsc(ownerId);
        int succeeded = 0;
        int skipped = 0;
        int failed = 0;

        for (AutomationRuleEntity rule : rules) {
            try {
                int[] counts = switch (rule.getTriggerType()) {
                    case "budget_threshold" -> evaluateBudgetRule(ownerId, rule);
                    case "transaction_created" -> evaluateTransactionRule(ownerId, rule);
                    default -> new int[] { 0, 1, 0 };
                };
                succeeded += counts[0];
                skipped += counts[1];
                failed += counts[2];
            } catch (Exception ex) {
                failed++;
                recordExecution(ownerId, rule.getId(), "rule", rule.getId(),
                        "rule_error:" + LocalDate.now(), "failed",
                        "Rule evaluation failed safely", ex.getMessage());
            }
        }
        return new AutomationRunSummaryResponse(rules.size(), succeeded, skipped, failed);
    }

    private int[] evaluateBudgetRule(String ownerId, AutomationRuleEntity rule) {
        Map<String, Object> condition = fromJson(rule.getConditionJson());
        Map<String, Object> action = fromJson(rule.getActionJson());
        double thresholdPercent = toDouble(condition.get("thresholdPercent"), 80.0);
        String filterCategoryId = trimToNull(asString(condition.get("categoryId")));
        String title = asString(action.get("title"));
        if (title == null || title.isBlank()) title = "Budget threshold reached";

        int succeeded = 0;
        int skipped = 0;
        for (BudgetSpendRow row : budgetRepository.findAllWithSpendByOwner(ownerId)) {
            BudgetEntity b = row.budget();
            if (b.getAmountLimitMinor() <= 0) continue;
            if (filterCategoryId != null && !filterCategoryId.equals(b.getCategoryId())) continue;

            long spent = row.spentMinor() == null ? 0L : row.spentMinor();
            double ratioPercent = (spent * 100.0) / b.getAmountLimitMinor();
            if (ratioPercent < thresholdPercent) continue;

            String dedupKey = "budget:" + b.getId() + ":" + b.getStartDate() + ":"
                    + b.getEndDate() + ":" + Math.round(thresholdPercent);
            if (executionRepository.existsByOwnerIdAndRuleIdAndDedupKey(ownerId, rule.getId(), dedupKey)) {
                skipped++;
                continue;
            }
            String body = String.format("Rule \"%s\": budget reached %.1f%% (threshold %.0f%%).",
                    rule.getName(), ratioPercent, thresholdPercent);
            notificationService.createIfEnabled(
                    ownerId, NotificationType.BUDGET, title, body,
                    rule.getId() + ":" + dedupKey, Instant.now());
            recordExecution(ownerId, rule.getId(), "budget", b.getId(), dedupKey, "succeeded", body, null);
            succeeded++;
        }
        return new int[] { succeeded, skipped, 0 };
    }

    private int[] evaluateTransactionRule(String ownerId, AutomationRuleEntity rule) {
        Map<String, Object> condition = fromJson(rule.getConditionJson());
        Map<String, Object> action = fromJson(rule.getActionJson());
        String contains = trimToNull(asString(condition.get("descriptionContains")));
        String containsLower = contains == null ? null : contains.toLowerCase();
        String requiredType = trimToNull(asString(condition.get("transactionType")));
        String title = asString(action.get("title"));
        if (title == null || title.isBlank()) title = "Automation transaction alert";

        int succeeded = 0;
        int skipped = 0;
        for (TransactionEntity tx : transactionRepository
                .findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc(ownerId)) {
            if (requiredType != null && !requiredType.equalsIgnoreCase(tx.getType().value())) continue;
            if (containsLower != null) {
                String desc = tx.getDescription() == null ? "" : tx.getDescription().toLowerCase();
                if (!desc.contains(containsLower)) continue;
            }
            String dedupKey = "tx:" + tx.getId();
            if (executionRepository.existsByOwnerIdAndRuleIdAndDedupKey(ownerId, rule.getId(), dedupKey)) {
                skipped++;
                continue;
            }
            String summary = "Matched transaction " + (tx.getDescription() == null ? tx.getId() : tx.getDescription());
            if ("create_notification".equals(rule.getActionType())) {
                notificationService.createIfEnabled(
                        ownerId, NotificationType.SYSTEM, title,
                        "Rule \"" + rule.getName() + "\": " + summary,
                        rule.getId() + ":" + dedupKey, Instant.now());
            }
            recordExecution(ownerId, rule.getId(), "transaction", tx.getId(), dedupKey, "succeeded", summary, null);
            succeeded++;
        }
        return new int[] { succeeded, skipped, 0 };
    }

    private void validateRule(
            String triggerType,
            Map<String, Object> condition,
            String actionType,
            Map<String, Object> action,
            String ownerId) {
        if ("budget_threshold".equals(triggerType)) {
            double threshold = toDouble(condition.get("thresholdPercent"), -1);
            if (threshold <= 0 || threshold > 500) {
                throw new IllegalArgumentException("thresholdPercent must be between 1 and 500");
            }
        }
        if ("bill_due".equals(triggerType)) {
            double days = toDouble(condition.get("daysBeforeDue"), -1);
            if (days < 0 || days > 90) {
                throw new IllegalArgumentException("daysBeforeDue must be between 0 and 90");
            }
        }
        if ("assign_category".equals(actionType)) {
            if (!"transaction_created".equals(triggerType)) {
                throw new IllegalArgumentException("assign_category requires trigger transaction_created");
            }
            String categoryId = trimToNull(asString(action.get("categoryId")));
            if (categoryId == null
                    || categoryRepository.findByIdAndOwnerIdAndDeletedAtIsNull(categoryId, ownerId).isEmpty()) {
                throw new IllegalArgumentException("assign_category requires a valid owned categoryId");
            }
        }
        if ("create_notification".equals(actionType)) {
            String title = trimToNull(asString(action.get("title")));
            if (title == null) {
                throw new IllegalArgumentException("create_notification requires a title");
            }
        }
    }

    private void recordExecution(
            String ownerId, String ruleId, String entityType, String entityId,
            String dedupKey, String status, String summary, String errorMessage) {
        String safeSummary = summary.length() > 500 ? summary.substring(0, 500) : summary;
        String safeError = errorMessage != null && errorMessage.length() > 1000
                ? errorMessage.substring(0, 1000) : errorMessage;
        executionRepository.save(new AutomationRuleExecutionEntity(
                UUID.randomUUID().toString(), ruleId, ownerId, entityType, entityId,
                dedupKey, status, safeSummary, safeError));
    }

    private String toJson(Map<String, Object> map) {
        try {
            return objectMapper.writeValueAsString(map);
        } catch (JsonProcessingException e) {
            throw new IllegalArgumentException("Invalid JSON payload for rule");
        }
    }

    private Map<String, Object> fromJson(String json) {
        try {
            return objectMapper.readValue(json, MAP_TYPE);
        } catch (JsonProcessingException e) {
            return Map.of();
        }
    }

    private static AutomationRuleResponse toResponse(AutomationRuleEntity e) {
        return new AutomationRuleResponse(
                e.getId(), e.getName(), e.getTriggerType(), e.getConditionJson(),
                e.getActionType(), e.getActionJson(), e.getPriority(), e.isEnabled(),
                e.getCreatedAt(), e.getUpdatedAt());
    }

    private static String asString(Object value) {
        return value == null ? null : value.toString();
    }

    private static String trimToNull(String value) {
        if (value == null) return null;
        String trimmed = value.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }

    private static double toDouble(Object value, double fallback) {
        if (value instanceof Number n) return n.doubleValue();
        if (value instanceof String s) {
            try { return Double.parseDouble(s); } catch (NumberFormatException ignored) { }
        }
        return fallback;
    }
}
