package com.personalfinance.features.budgets;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.budgets.entity.BudgetEntity;
import com.personalfinance.features.budgets.entity.BudgetPeriodType;
import com.personalfinance.features.budgets.entity.BudgetScope;
import com.personalfinance.features.budgets.dto.CreateBudgetRequest;
import com.personalfinance.features.budgets.repository.BudgetRepository;
import com.personalfinance.features.budgets.repository.BudgetSpendRow;
import com.personalfinance.features.budgets.service.BudgetService;
import com.personalfinance.features.categories.repository.CategoryRepository;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.time.LocalDate;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class BudgetServiceTest {
    @Mock private BudgetRepository budgetRepository;
    @Mock private CategoryRepository categoryRepository;
    @Mock private AccountRepository accountRepository;
    @Mock private AuditLogService auditLogService;
    @Mock private SyncChangeCaptureService changeCapture;
    @InjectMocks private BudgetService service;

    @Test
    void calculatesRemainingAndUnclampedUtilizationFromMinorUnits() {
        BudgetEntity budget = new BudgetEntity("budget", "owner", null, BudgetScope.CATEGORY,
                BudgetPeriodType.CUSTOM, "category", null, 10_000, "USD",
                LocalDate.of(2026, 1, 1), LocalDate.of(2026, 1, 31), false);
        when(budgetRepository.findSummary("owner", "budget"))
                .thenReturn(Optional.of(new BudgetSpendRow(budget, 12_500L)));

        var response = service.summary("owner", "budget");

        assertEquals(-2_500, response.remainingMinor());
        assertEquals("125.00", response.utilizationPercent().toPlainString());
    }

    @Test
    void hidesBudgetsOutsideOwnerScope() {
        when(budgetRepository.findSummary("owner-b", "budget" )).thenReturn(Optional.empty());
        assertThrows(ResourceNotFoundException.class, () -> service.summary("owner-b", "budget"));
    }

    @Test
    void rejectsUnsupportedCurrencyBeforePersisting() {
        var request = new CreateBudgetRequest("Budget", BudgetScope.OVERALL, BudgetPeriodType.MONTHLY,
                null, null, 10_000L, "ZZZ", LocalDate.of(2026, 1, 1),
                LocalDate.of(2026, 1, 31), false);
        assertThrows(IllegalArgumentException.class, () -> service.create("owner", request));
    }
}
