package com.personalfinance.features.transactions;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.common.idempotency.RestCreateIdempotencyService;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.categories.entity.CategoryEntity;
import com.personalfinance.features.categories.entity.CategoryType;
import com.personalfinance.features.categories.repository.CategoryRepository;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.dto.TransactionResponse;
import com.personalfinance.features.transactions.dto.UpdateTransactionRequest;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import com.personalfinance.features.transactions.service.TransactionService;
import jakarta.persistence.EntityManager;
import jakarta.persistence.Query;
import org.junit.jupiter.api.Test;

import java.time.Instant;
import java.time.LocalDate;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class TransactionServiceTest {
    private final TransactionRepository txRepo = mock(TransactionRepository.class);
    private final CategoryRepository categoryRepo = mock(CategoryRepository.class);
    private final EntityManager entityManager = mock(EntityManager.class);
    private final AuditLogService auditLogService = mock(AuditLogService.class);
    private final SyncChangeCaptureService changeCapture = mock(SyncChangeCaptureService.class);
    private final RestCreateIdempotencyService idempotency = mock(RestCreateIdempotencyService.class);

    private TransactionService service() {
        return new TransactionService(txRepo, categoryRepo, entityManager, auditLogService, changeCapture, idempotency);
    }

    @Test
    void completedTypesHaveExplicitBalanceEffects() {
        assertEquals(Map.of("source", 100L), TransactionService.deltaFor(
                TransactionType.INCOME, TransactionStatus.COMPLETED, "source", null, 100));
        assertEquals(Map.of("source", -100L), TransactionService.deltaFor(
                TransactionType.EXPENSE, TransactionStatus.COMPLETED, "source", null, 100));
        assertEquals(Map.of("source", 100L), TransactionService.deltaFor(
                TransactionType.REFUND, TransactionStatus.COMPLETED, "source", null, 100));
        assertEquals(Map.of("source", -100L), TransactionService.deltaFor(
                TransactionType.REVERSAL, TransactionStatus.COMPLETED, "source", null, 100));
        assertEquals(Map.of("source", 100L), TransactionService.deltaFor(
                TransactionType.ADJUSTMENT, TransactionStatus.COMPLETED, "source", null, 100));
        assertEquals(Map.of("source", -100L, "destination", 100L), TransactionService.deltaFor(
                TransactionType.TRANSFER, TransactionStatus.COMPLETED, "source", "destination", 100));
    }

    @Test
    void nonCompletedTransactionsDoNotChangeBalances() {
        assertEquals(Map.of(), TransactionService.deltaFor(TransactionType.INCOME,
                TransactionStatus.PENDING, "source", null, 100));
        assertEquals(Map.of(), TransactionService.deltaFor(TransactionType.EXPENSE,
                TransactionStatus.REVERSED, "source", null, 100));
    }

    @Test
    void rejectsInvalidTransferCurrencyTimezoneAndForeignOwner() {
        TransactionService svc = service();
        Instant utcInstant = Instant.parse("2026-12-20T10:00:00Z");

        // Local date mismatch for timezone
        assertThrows(IllegalArgumentException.class, () -> svc.createWithId("u1", "t1",
                new CreateTransactionRequest(TransactionType.EXPENSE, "a1", null, null, 500L, "INR",
                        utcInstant, LocalDate.of(2026, 12, 21), "UTC", "Dinner", null, null, null,
                        TransactionStatus.COMPLETED, null)));

        // Non-transfer with destination account
        assertThrows(IllegalArgumentException.class, () -> svc.createWithId("u1", "t2",
                new CreateTransactionRequest(TransactionType.EXPENSE, "a1", "a2", null, 500L, "INR",
                        utcInstant, LocalDate.of(2026, 12, 20), "UTC", "Dinner", null, null, null,
                        TransactionStatus.COMPLETED, null)));

        // Owner isolation on get
        when(txRepo.findByIdAndOwnerIdAndDeletedAtIsNull("t_other", "u2")).thenReturn(Optional.empty());
        assertThrows(ResourceNotFoundException.class, () -> svc.get("u2", "t_other"));
    }

    @Test
    void createsUpdatesAndDeletesWithBalanceUpdateAndChangeCapture() {
        TransactionService svc = service();
        Instant utcInstant = Instant.parse("2026-12-20T10:00:00Z");
        Query selectQuery = mock(Query.class);
        Query updateQuery = mock(Query.class);

        when(entityManager.createNativeQuery(anyString())).thenAnswer(inv -> {
            String sql = inv.getArgument(0);
            return sql.trim().toLowerCase().startsWith("select") ? selectQuery : updateQuery;
        });
        when(selectQuery.setParameter(anyString(), any())).thenReturn(selectQuery);
        when(selectQuery.getResultList()).thenReturn(Collections.singletonList(new Object[]{"a1", "INR", "active", 10000L, Boolean.TRUE}));
        when(updateQuery.setParameter(anyString(), any())).thenReturn(updateQuery);
        when(updateQuery.executeUpdate()).thenReturn(1);
        when(categoryRepo.findByIdAndOwnerIdAndDeletedAtIsNull("cat1", "u1"))
                .thenReturn(Optional.of(new CategoryEntity("cat1", "u1", "Food", CategoryType.EXPENSE, "food", "#ff0000", null)));
        when(txRepo.saveAndFlush(any(TransactionEntity.class))).thenAnswer(inv -> inv.getArgument(0));

        TransactionResponse created = svc.createWithId("u1", "tx1",
                new CreateTransactionRequest(TransactionType.EXPENSE, "a1", null, "cat1", 2500L, "INR",
                        utcInstant, LocalDate.of(2026, 12, 20), "UTC", "Lunch", null, null, null,
                        TransactionStatus.COMPLETED, null));

        assertEquals("tx1", created.id());
        assertEquals(2500L, created.amountMinor());
        verify(updateQuery).setParameter("balance", 7500L);
        verify(changeCapture).upsert(eq("u1"), eq("transaction"), eq("tx1"), any());

        // Delete reverses balance and emits tombstone
        TransactionEntity stored = new TransactionEntity(
                "tx1", "u1", "a1", null, "cat1", TransactionType.EXPENSE, 2500L, "INR",
                utcInstant, LocalDate.of(2026, 12, 20), "UTC", "Lunch", null, null, null,
                TransactionStatus.COMPLETED, null);
        when(txRepo.findForUpdate("tx1", "u1")).thenReturn(Optional.of(stored));
        when(selectQuery.getResultList()).thenReturn(Collections.singletonList(new Object[]{"a1", "INR", "active", 7500L, Boolean.TRUE}));

        svc.delete("u1", "tx1");
        verify(updateQuery).setParameter("balance", 10000L);
        verify(changeCapture).tombstone("u1", "transaction", "tx1");
    }

    @Test
    void rejectsInactiveAccountOnCreate() {
        TransactionService svc = service();
        Instant utcInstant = Instant.parse("2026-12-20T10:00:00Z");
        Query selectQuery = mock(Query.class);
        when(entityManager.createNativeQuery(anyString())).thenReturn(selectQuery);
        when(selectQuery.setParameter(anyString(), any())).thenReturn(selectQuery);
        when(selectQuery.getResultList()).thenReturn(Collections.singletonList(new Object[]{"a1", "INR", "archived", 10000L, Boolean.TRUE}));

        assertThrows(ConflictException.class, () -> svc.createWithId("u1", "tx_arch",
                new CreateTransactionRequest(TransactionType.INCOME, "a1", null, null, 1000L, "INR",
                        utcInstant, LocalDate.of(2026, 12, 20), "UTC", "Salary", null, null, null,
                        TransactionStatus.COMPLETED, null)));
    }

    @Test
    void incomeIncreasesBalanceAndRejectsExpenseCategory() {
        TransactionService svc = service();
        Instant utcInstant = Instant.parse("2026-12-28T09:30:00Z");
        Query selectQuery = mock(Query.class);
        Query updateQuery = mock(Query.class);
        when(entityManager.createNativeQuery(anyString())).thenAnswer(inv -> {
            String sql = inv.getArgument(0);
            return sql.startsWith("select ") ? selectQuery : updateQuery;
        });
        when(selectQuery.setParameter(anyString(), any())).thenReturn(selectQuery);
        when(selectQuery.getResultList()).thenReturn(Collections.singletonList(new Object[]{"a1", "INR", "active", 10000L, Boolean.TRUE}));
        when(updateQuery.setParameter(anyString(), any())).thenReturn(updateQuery);
        when(updateQuery.executeUpdate()).thenReturn(1);

        when(categoryRepo.findByIdAndOwnerIdAndDeletedAtIsNull("cat_exp", "u1"))
                .thenReturn(Optional.of(new CategoryEntity("cat_exp", "u1", "Food", CategoryType.EXPENSE, "food", "#ff0000", null)));
        assertThrows(IllegalArgumentException.class, () -> svc.createWithId("u1", "inc_bad_cat",
                new CreateTransactionRequest(TransactionType.INCOME, "a1", null, "cat_exp", 5000L, "INR",
                        utcInstant, LocalDate.of(2026, 12, 28), "Asia/Kolkata", "Bonus", "Acme", null, null,
                        TransactionStatus.COMPLETED, null)));

        when(categoryRepo.findByIdAndOwnerIdAndDeletedAtIsNull("cat_inc", "u1"))
                .thenReturn(Optional.of(new CategoryEntity("cat_inc", "u1", "Salary", CategoryType.INCOME, "payments", "#10b981", null)));
        when(txRepo.saveAndFlush(any(TransactionEntity.class))).thenAnswer(inv -> inv.getArgument(0));

        TransactionResponse created = svc.createWithId("u1", "inc_1",
                new CreateTransactionRequest(TransactionType.INCOME, "a1", null, "cat_inc", 5000L, "INR",
                        utcInstant, LocalDate.of(2026, 12, 28), "Asia/Kolkata", "Salary", "Acme Corp", null, null,
                        TransactionStatus.COMPLETED, null));

        assertEquals(TransactionType.INCOME, created.type());
        assertEquals(5000L, created.amountMinor());
        assertEquals(LocalDate.of(2026, 12, 28), created.localDate());
        assertEquals("Acme Corp", created.payeePayer());
        verify(updateQuery).setParameter("balance", 15000L);
        verify(changeCapture).upsert(eq("u1"), eq("transaction"), eq("inc_1"), any());
    }

    @Test
    void expenseRejectsIncomeCategoryAndPendingSkipsBalanceUpdate() {
        TransactionService svc = service();
        Instant utcInstant = Instant.parse("2026-12-28T11:00:00Z");
        Query selectQuery = mock(Query.class);
        Query updateQuery = mock(Query.class);
        when(entityManager.createNativeQuery(anyString())).thenAnswer(inv -> {
            String sql = inv.getArgument(0);
            return sql.startsWith("select ") ? selectQuery : updateQuery;
        });
        when(selectQuery.setParameter(anyString(), any())).thenReturn(selectQuery);
        when(selectQuery.getResultList()).thenReturn(Collections.singletonList(new Object[]{"a1", "INR", "active", 10000L, Boolean.TRUE}));

        when(categoryRepo.findByIdAndOwnerIdAndDeletedAtIsNull("cat_inc", "u1"))
                .thenReturn(Optional.of(new CategoryEntity("cat_inc", "u1", "Salary", CategoryType.INCOME, "payments", "#10b981", null)));
        assertThrows(IllegalArgumentException.class, () -> svc.createWithId("u1", "exp_bad_cat",
                new CreateTransactionRequest(TransactionType.EXPENSE, "a1", null, "cat_inc", 2000L, "INR",
                        utcInstant, LocalDate.of(2026, 12, 28), "Asia/Kolkata", "Lunch", "Cafe", null, null,
                        TransactionStatus.COMPLETED, null)));

        when(categoryRepo.findByIdAndOwnerIdAndDeletedAtIsNull("cat_exp", "u1"))
                .thenReturn(Optional.of(new CategoryEntity("cat_exp", "u1", "Food", CategoryType.EXPENSE, "food", "#ff0000", null)));
        when(txRepo.saveAndFlush(any(TransactionEntity.class))).thenAnswer(inv -> inv.getArgument(0));

        TransactionResponse pending = svc.createWithId("u1", "exp_pend",
                new CreateTransactionRequest(TransactionType.EXPENSE, "a1", null, "cat_exp", 2000L, "INR",
                        utcInstant, LocalDate.of(2026, 12, 28), "Asia/Kolkata", "Order", "Store", null, null,
                        TransactionStatus.PENDING, null));

        assertEquals(TransactionStatus.PENDING, pending.status());
        verify(updateQuery, org.mockito.Mockito.never()).executeUpdate();
        verify(changeCapture).upsert(eq("u1"), eq("transaction"), eq("exp_pend"), any());
    }

    @Test
    void transferMovesBalanceAtomicallyAndRejectsCrossCurrencyOrSameAccount() {
        TransactionService svc = service();
        Instant utcInstant = Instant.parse("2026-12-28T12:00:00Z");

        assertThrows(IllegalArgumentException.class, () -> svc.createWithId("u1", "tr_same",
                new CreateTransactionRequest(TransactionType.TRANSFER, "a1", "a1", null, 1000L, "INR",
                        utcInstant, LocalDate.of(2026, 12, 28), "UTC", "Self", null, null, null,
                        TransactionStatus.COMPLETED, null)));

        Query selectQuery = mock(Query.class);
        Query updateQuery = mock(Query.class);
        when(entityManager.createNativeQuery(anyString())).thenAnswer(inv -> {
            String sql = inv.getArgument(0);
            return sql.startsWith("select ") ? selectQuery : updateQuery;
        });
        when(selectQuery.setParameter(anyString(), any())).thenReturn(selectQuery);
        when(selectQuery.getResultList()).thenReturn(List.of(
                new Object[]{"a1", "INR", "active", 10000L, Boolean.TRUE},
                new Object[]{"a2", "USD", "active", 5000L, Boolean.TRUE}
        ));

        assertThrows(IllegalArgumentException.class, () -> svc.createWithId("u1", "tr_cross_fx",
                new CreateTransactionRequest(TransactionType.TRANSFER, "a1", "a2", null, 1000L, "INR",
                        utcInstant, LocalDate.of(2026, 12, 28), "UTC", "Cross", null, null, null,
                        TransactionStatus.COMPLETED, null)));

        when(selectQuery.getResultList()).thenReturn(List.of(
                new Object[]{"a1", "INR", "active", 10000L, Boolean.TRUE},
                new Object[]{"a2", "INR", "active", 4000L, Boolean.TRUE}
        ));
        when(updateQuery.setParameter(anyString(), any())).thenReturn(updateQuery);
        when(updateQuery.executeUpdate()).thenReturn(1);
        when(txRepo.saveAndFlush(any(TransactionEntity.class))).thenAnswer(inv -> inv.getArgument(0));

        TransactionResponse created = svc.createWithId("u1", "tr_ok",
                new CreateTransactionRequest(TransactionType.TRANSFER, "a1", "a2", null, 2500L, "INR",
                        utcInstant, LocalDate.of(2026, 12, 28), "UTC", "Savings", null, null, null,
                        TransactionStatus.COMPLETED, null));

        assertEquals(TransactionType.TRANSFER, created.type());
        assertEquals(2500L, created.amountMinor());
        verify(updateQuery).setParameter("balance", 7500L);
        verify(updateQuery).setParameter("balance", 6500L);
        verify(changeCapture).upsert(eq("u1"), eq("transaction"), eq("tr_ok"), any());
    }
}
