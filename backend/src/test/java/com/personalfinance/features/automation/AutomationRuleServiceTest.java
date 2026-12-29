package com.personalfinance.features.automation;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.features.automation.entity.AutomationRuleEntity;
import com.personalfinance.features.automation.repository.AutomationRuleExecutionRepository;
import com.personalfinance.features.automation.repository.AutomationRuleRepository;
import com.personalfinance.features.automation.service.AutomationRuleService;
import com.personalfinance.features.budgets.entity.BudgetEntity;
import com.personalfinance.features.budgets.entity.BudgetPeriodType;
import com.personalfinance.features.budgets.entity.BudgetScope;
import com.personalfinance.features.budgets.repository.BudgetRepository;
import com.personalfinance.features.budgets.repository.BudgetSpendRow;
import com.personalfinance.features.categories.repository.CategoryRepository;
import com.personalfinance.features.notifications.entity.NotificationType;
import com.personalfinance.features.notifications.service.NotificationService;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import org.junit.jupiter.api.Test;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class AutomationRuleServiceTest {
    private final AutomationRuleRepository ruleRepository = mock(AutomationRuleRepository.class);
    private final AutomationRuleExecutionRepository executionRepository = mock(AutomationRuleExecutionRepository.class);
    private final BudgetRepository budgetRepository = mock(BudgetRepository.class);
    private final TransactionRepository transactionRepository = mock(TransactionRepository.class);
    private final CategoryRepository categoryRepository = mock(CategoryRepository.class);
    private final NotificationService notificationService = mock(NotificationService.class);
    private final AutomationRuleService service = new AutomationRuleService(
            ruleRepository, executionRepository, budgetRepository, transactionRepository,
            categoryRepository, notificationService, new ObjectMapper());

    @Test
    void triggersBudgetAlertOnceAndDeduplicatesSecondRun() {
        AutomationRuleEntity rule = new AutomationRuleEntity(
                "r1", "u1", "Food 80%", "budget_threshold",
                "{\"thresholdPercent\":80}", "create_notification",
                "{\"title\":\"High spend\"}", 10, true);
        BudgetEntity budget = new BudgetEntity(
                "b1", "u1", "Food", BudgetScope.CATEGORY, BudgetPeriodType.MONTHLY,
                "cat_food", null, 100000L, "INR",
                LocalDate.of(2026, 4, 1), LocalDate.of(2026, 4, 30), true);

        when(ruleRepository.findAllByOwnerIdAndEnabledTrueOrderByPriorityAscCreatedAtAsc("u1"))
                .thenReturn(List.of(rule));
        when(budgetRepository.findAllWithSpendByOwner("u1"))
                .thenReturn(List.of(new BudgetSpendRow(budget, 90000L)));
        when(executionRepository.existsByOwnerIdAndRuleIdAndDedupKey(eq("u1"), eq("r1"), anyString()))
                .thenReturn(false, true);

        var first = service.evaluateRulesNow("u1");
        assertThat(first.succeededCount()).isEqualTo(1);
        assertThat(first.skippedCount()).isEqualTo(0);

        var second = service.evaluateRulesNow("u1");
        assertThat(second.succeededCount()).isEqualTo(0);
        assertThat(second.skippedCount()).isEqualTo(1);

        verify(notificationService, times(1)).createIfEnabled(
                eq("u1"), eq(NotificationType.BUDGET), eq("High spend"), anyString(), anyString(), any(Instant.class));
    }
}
