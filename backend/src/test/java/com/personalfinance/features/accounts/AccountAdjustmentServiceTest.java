package com.personalfinance.features.accounts;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.common.idempotency.RestCreateIdempotencyService;
import com.personalfinance.features.accounts.dto.AdjustAccountBalanceRequest;
import com.personalfinance.features.accounts.entity.AccountAdjustmentEntity;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.entity.AccountStatus;
import com.personalfinance.features.accounts.repository.AccountAdjustmentRepository;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.accounts.service.AccountAdjustmentService;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.dto.TransactionResponse;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.service.TransactionService;
import jakarta.persistence.EntityManager;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.jdbc.core.JdbcTemplate;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class AccountAdjustmentServiceTest {
    @Mock private AccountRepository accountRepository;
    @Mock private AccountAdjustmentRepository adjustmentRepository;
    @Mock private TransactionService transactionService;
    @Mock private AuditLogService auditLogService;
    @Mock private SyncChangeCaptureService changeCapture;
    @Mock private RestCreateIdempotencyService idempotency;
    @Mock private EntityManager entityManager;
    @Mock private JdbcTemplate jdbc;
    @InjectMocks private AccountAdjustmentService service;

    @Test
    void positiveAdjustmentCreatesAdjustmentTransactionAndHistoryRow() {
        AccountEntity account = account(AccountStatus.ACTIVE, 10_000L);
        when(accountRepository.findForUpdate("acc-1", "owner-a")).thenReturn(Optional.of(account));
        when(transactionService.createWithId(eq("owner-a"), any(), any())).thenAnswer(inv -> {
            CreateTransactionRequest req = inv.getArgument(2);
            return new TransactionResponse(
                    inv.getArgument(1), req.sourceAccountId(), null, null,
                    req.type(), req.amountMinor(), req.currencyCode(), req.occurredAtUtc(),
                    req.localDate(), req.timezoneId(), req.description(), req.payeePayer(),
                    req.paymentMethod(), req.referenceNumber(), req.status(), req.notes(),
                    false, Instant.now(), Instant.now());
        });
        when(adjustmentRepository.saveAndFlush(any(AccountAdjustmentEntity.class)))
                .thenAnswer(inv -> inv.getArgument(0));

        var response = service.adjustBalance(
                "owner-a",
                "acc-1",
                new AdjustAccountBalanceRequest(15_000L, "Bank statement match",
                        Instant.parse("2026-12-20T10:00:00Z"), LocalDate.of(2026, 12, 20), "UTC", null),
                null);

        ArgumentCaptor<CreateTransactionRequest> txCaptor = ArgumentCaptor.forClass(CreateTransactionRequest.class);
        verify(transactionService).createWithId(eq("owner-a"), any(), txCaptor.capture());
        assertEquals(TransactionType.ADJUSTMENT, txCaptor.getValue().type());
        assertEquals(5_000L, txCaptor.getValue().amountMinor());
        assertEquals("increase", response.adjustmentType());
        assertEquals(10_000L, response.previousBalanceMinor());
        assertEquals(15_000L, response.newBalanceMinor());
        assertEquals(5_000L, response.adjustmentDeltaMinor());
        verify(entityManager).refresh(account);
        verify(changeCapture).upsert(eq("owner-a"), eq("account"), eq("acc-1"), any());
    }

    @Test
    void negativeAdjustmentCreatesReversalTransaction() {
        AccountEntity account = account(AccountStatus.ACTIVE, 10_000L);
        when(accountRepository.findForUpdate("acc-1", "owner-a")).thenReturn(Optional.of(account));
        when(transactionService.createWithId(eq("owner-a"), any(), any())).thenAnswer(inv -> {
            CreateTransactionRequest req = inv.getArgument(2);
            return new TransactionResponse(
                    inv.getArgument(1), req.sourceAccountId(), null, null,
                    req.type(), req.amountMinor(), req.currencyCode(), req.occurredAtUtc(),
                    req.localDate(), req.timezoneId(), req.description(), req.payeePayer(),
                    req.paymentMethod(), req.referenceNumber(), req.status(), req.notes(),
                    false, Instant.now(), Instant.now());
        });
        when(adjustmentRepository.saveAndFlush(any(AccountAdjustmentEntity.class)))
                .thenAnswer(inv -> inv.getArgument(0));

        var response = service.adjustBalance(
                "owner-a",
                "acc-1",
                new AdjustAccountBalanceRequest(7_500L, "Missing fee reconciliation",
                        Instant.parse("2026-12-20T10:00:00Z"), LocalDate.of(2026, 12, 20), "UTC", "correction"),
                null);

        ArgumentCaptor<CreateTransactionRequest> txCaptor = ArgumentCaptor.forClass(CreateTransactionRequest.class);
        verify(transactionService).createWithId(eq("owner-a"), any(), txCaptor.capture());
        assertEquals(TransactionType.REVERSAL, txCaptor.getValue().type());
        assertEquals(2_500L, txCaptor.getValue().amountMinor());
        assertEquals("correction", response.adjustmentType());
        assertEquals(-2_500L, response.adjustmentDeltaMinor());
    }

    @Test
    void rejectsClosedOrFrozenAccountZeroDeltaAndForeignOwner() {
        when(accountRepository.findForUpdate("acc-1", "owner-a"))
                .thenReturn(Optional.of(account(AccountStatus.CLOSED, 10_000L)));
        assertThrows(ConflictException.class, () -> service.adjustBalance(
                "owner-a", "acc-1",
                new AdjustAccountBalanceRequest(12_000L, "Test", null, null, null, null), null));

        when(accountRepository.findForUpdate("acc-1", "owner-a"))
                .thenReturn(Optional.of(account(AccountStatus.ACTIVE, 10_000L)));
        assertThrows(IllegalArgumentException.class, () -> service.adjustBalance(
                "owner-a", "acc-1",
                new AdjustAccountBalanceRequest(10_000L, "Same", null, null, null, null), null));

        when(accountRepository.findForUpdate("acc-1", "owner-b"))
                .thenReturn(Optional.empty());
        assertThrows(ResourceNotFoundException.class, () -> service.adjustBalance(
                "owner-b", "acc-1",
                new AdjustAccountBalanceRequest(12_000L, "Foreign", null, null, null, null), null));

        verifyNoInteractions(transactionService, adjustmentRepository);
    }

    private static AccountEntity account(AccountStatus status, long balanceMinor) {
        return new AccountEntity("acc-1", "owner-a", "Main", "Bank Account", null, null,
                10_000L, balanceMinor, "USD", status, 0L, BigDecimal.ZERO, null, null);
    }
}
