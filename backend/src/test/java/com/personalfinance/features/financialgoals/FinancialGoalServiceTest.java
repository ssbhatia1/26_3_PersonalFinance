package com.personalfinance.features.financialgoals;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.entity.AccountStatus;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.financialgoals.dto.CreateFinancialGoalRequest;
import com.personalfinance.features.financialgoals.dto.FinancialGoalResponse;
import com.personalfinance.features.financialgoals.dto.UpdateFinancialGoalRequest;
import com.personalfinance.features.financialgoals.entity.FinancialGoalEntity;
import com.personalfinance.features.financialgoals.entity.GoalStatus;
import com.personalfinance.features.financialgoals.repository.FinancialGoalRepository;
import com.personalfinance.features.financialgoals.service.FinancialGoalService;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class FinancialGoalServiceTest {
    @Mock private FinancialGoalRepository goalRepository;
    @Mock private AccountRepository accountRepository;
    @Mock private AuditLogService auditLogService;
    @Mock private SyncChangeCaptureService changeCapture;
    @InjectMocks private FinancialGoalService service;

    @Test
    void createsGoalAndCalculatesRemainingAndProgressPrecisely() {
        when(goalRepository.save(any(FinancialGoalEntity.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));

        FinancialGoalResponse response = service.create("owner", createRequest("Emergency fund", 100_00, 25_00,
                "USD", LocalDate.now().plusDays(40), null));

        assertEquals(7_500, response.remainingMinor());
        assertEquals(new BigDecimal("25.00"), response.percentageCompleted());
        assertEquals(GoalStatus.ACTIVE, response.status());
        assertEquals("savings", response.icon());
        verify(auditLogService).record("owner", null, "financial_goal", response.id(), "create");
    }

    @Test
    void handlesCompletedAndOverdueGoalsAndSummarizesCurrenciesSeparately() {
        LocalDate today = LocalDate.now();
        FinancialGoalEntity completed = goal("complete", 10_000, 10_000, "USD", today.plusDays(2));
        FinancialGoalEntity overdue = goal("late", 20_000, 5_000, "USD", today.minusDays(1));
        FinancialGoalEntity otherCurrency = goal("other", 30_000, 0, "INR", today.plusDays(20));
        when(goalRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByTargetDateAscCreatedAtAsc("owner"))
                .thenReturn(List.of(completed, overdue, otherCurrency));
        when(goalRepository.findByIdAndOwnerIdAndDeletedAtIsNull("complete", "owner"))
                .thenReturn(Optional.of(completed));
        when(goalRepository.findByIdAndOwnerIdAndDeletedAtIsNull("late", "owner"))
                .thenReturn(Optional.of(overdue));

        var summary = service.summary("owner");
        var completedResponse = service.get("owner", "complete");
        var overdueResponse = service.get("owner", "late");

        assertEquals(3, summary.goalCount());
        assertEquals(1, summary.completedCount());
        assertEquals(1, summary.overdueCount());
        assertEquals(1, summary.activeCount());
        assertEquals(2, summary.byCurrency().size());
        assertEquals("INR", summary.byCurrency().get(0).currencyCode());
        assertEquals(GoalStatus.COMPLETED, completedResponse.status());
        assertEquals(new BigDecimal("100.00"), completedResponse.percentageCompleted());
        assertEquals(GoalStatus.OVERDUE, overdueResponse.status());
    }

    @Test
    void rejectsInvalidTargetSavedAmountCurrencyAndLinkedAccount() {
        when(accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull("account", "owner"))
                .thenReturn(Optional.of(account("USD")));
        assertThrows(IllegalArgumentException.class, () -> service.create("owner",
                createRequest("Bad target", 0, 0, "USD", LocalDate.now().plusDays(1), null)));
        assertThrows(IllegalArgumentException.class, () -> service.create("owner",
                createRequest("Over target", 100, 101, "USD", LocalDate.now().plusDays(1), null)));
        assertThrows(IllegalArgumentException.class, () -> service.create("owner",
                createRequest("Bad currency", 100, 0, "usd", LocalDate.now().plusDays(1), null)));
        assertThrows(IllegalArgumentException.class, () -> service.create("owner",
                createRequest("Wrong account currency", 100, 0, "INR", LocalDate.now().plusDays(1), "account")));
        when(accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull("foreign", "owner"))
                .thenReturn(Optional.empty());
        assertThrows(ResourceNotFoundException.class, () -> service.create("owner",
                createRequest("Foreign account", 100, 0, "USD", LocalDate.now().plusDays(1), "foreign")));
        verify(goalRepository, never()).save(any());
    }

    @Test
    void updatingTargetCanCompleteGoalAndDeletionRemainsSoftAndOwnerScoped() {
        FinancialGoalEntity goal = goal("goal", 10_000, 5_000, "USD", LocalDate.now().plusDays(1));
        when(goalRepository.findForUpdate("goal", "owner")).thenReturn(Optional.of(goal));
        when(goalRepository.save(goal)).thenReturn(goal);
        var updated = service.update("owner", "goal", new UpdateFinancialGoalRequest("House", 20_000L,
                20_000L, "USD", LocalDate.now().plusYears(1), null, "home"));
        assertEquals(GoalStatus.COMPLETED, updated.status());
        assertEquals(0, updated.remainingMinor());
        service.delete("owner", "goal");
        assertNotNull(goal.getDeletedAt());
        when(goalRepository.findByIdAndOwnerIdAndDeletedAtIsNull("goal", "other")).thenReturn(Optional.empty());
        assertThrows(ResourceNotFoundException.class, () -> service.get("other", "goal"));
    }

    private static CreateFinancialGoalRequest createRequest(String name, long target, long current,
            String currency, LocalDate date, String accountId) {
        return new CreateFinancialGoalRequest(name, target, current, currency, date, accountId, null);
    }

    private static FinancialGoalEntity goal(String id, long target, long current, String currency, LocalDate date) {
        return new FinancialGoalEntity(id, "owner", id, target, current, currency, date, null, "savings");
    }

    private static AccountEntity account(String currency) {
        return new AccountEntity("account", "owner", "Savings", "Savings Account", null, null,
                0, 0, currency, AccountStatus.ACTIVE, 0, BigDecimal.ZERO, null, null);
    }
}
