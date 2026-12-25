package com.personalfinance.features.accounts.service;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.common.idempotency.RestCreateIdempotencyService;
import com.personalfinance.features.accounts.dto.AccountAdjustmentResponse;
import com.personalfinance.features.accounts.dto.AccountReconciliationResponse;
import com.personalfinance.features.accounts.dto.AdjustAccountBalanceRequest;
import com.personalfinance.features.accounts.entity.AccountAdjustmentEntity;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.entity.AccountStatus;
import com.personalfinance.features.accounts.repository.AccountAdjustmentRepository;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.dto.TransactionResponse;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.service.TransactionService;
import jakarta.persistence.EntityManager;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.UUID;

@Service
public class AccountAdjustmentService {
    private static final Set<String> VALID_ADJUSTMENT_TYPES = Set.of("increase", "decrease", "correction");

    private final AccountRepository accountRepository;
    private final AccountAdjustmentRepository adjustmentRepository;
    private final TransactionService transactionService;
    private final AuditLogService auditLogService;
    private final SyncChangeCaptureService changeCapture;
    private final RestCreateIdempotencyService idempotency;
    private final EntityManager entityManager;
    private final JdbcTemplate jdbc;

    public AccountAdjustmentService(
            AccountRepository accountRepository,
            AccountAdjustmentRepository adjustmentRepository,
            TransactionService transactionService,
            AuditLogService auditLogService,
            SyncChangeCaptureService changeCapture,
            RestCreateIdempotencyService idempotency,
            EntityManager entityManager,
            JdbcTemplate jdbc) {
        this.accountRepository = accountRepository;
        this.adjustmentRepository = adjustmentRepository;
        this.transactionService = transactionService;
        this.auditLogService = auditLogService;
        this.changeCapture = changeCapture;
        this.idempotency = idempotency;
        this.entityManager = entityManager;
        this.jdbc = jdbc;
    }

    @Transactional
    public AccountAdjustmentResponse adjustBalance(
            String ownerId,
            String accountId,
            AdjustAccountBalanceRequest request,
            String idempotencyKey) {
        if (idempotencyKey == null) {
            return applyAdjustment(ownerId, accountId, request);
        }
        return idempotency.execute(
                ownerId,
                "account_adjustment_create:" + accountId,
                idempotencyKey,
                request,
                AccountAdjustmentResponse.class,
                () -> applyAdjustment(ownerId, accountId, request));
    }

    @Transactional(readOnly = true)
    public List<AccountAdjustmentResponse> listAdjustments(String ownerId, String accountId) {
        accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull(accountId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found"));
        return adjustmentRepository.findAllByOwnerIdAndAccountIdOrderByCreatedAtDescIdDesc(ownerId, accountId)
                .stream()
                .map(AccountAdjustmentService::toResponse)
                .toList();
    }

    @Transactional(readOnly = true)
    public AccountReconciliationResponse reconcile(String ownerId, String accountId) {
        AccountEntity account = accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull(accountId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found"));
        Object[] row = jdbc.queryForObject("""
                SELECT
                    COALESCE(SUM(CASE
                        WHEN t.status <> 'completed' THEN 0
                        WHEN t.type IN ('income', 'refund', 'adjustment') AND t.source_account_id = ? THEN t.amount_minor
                        WHEN t.type IN ('expense', 'reversal') AND t.source_account_id = ? THEN -t.amount_minor
                        WHEN t.type = 'transfer' AND t.source_account_id = ? THEN -t.amount_minor
                        WHEN t.type = 'transfer' AND t.destination_account_id = ? THEN t.amount_minor
                        ELSE 0
                    END), 0) AS ledger_delta_minor,
                    COUNT(*) AS active_tx_count
                FROM transactions t
                WHERE t.owner_id = ?
                  AND t.deleted_at IS NULL
                  AND (t.source_account_id = ? OR t.destination_account_id = ?)
                """, (rs, idx) -> new Object[]{rs.getBigDecimal(1), rs.getLong(2)},
                accountId, accountId, accountId, accountId, ownerId, accountId, accountId);

        long ledgerDeltaMinor = ((BigDecimal) row[0]).longValueExact();
        long activeTxCount = (Long) row[1];
        Long adjustmentCount = jdbc.queryForObject("""
                SELECT COUNT(*) FROM account_adjustments WHERE owner_id = ? AND account_id = ?
                """, Long.class, ownerId, accountId);

        long expectedBalanceMinor = Math.addExact(account.getOpeningBalanceMinor(), ledgerDeltaMinor);
        long storedBalanceMinor = account.getCurrentBalanceMinor();
        long discrepancyMinor = Math.subtractExact(storedBalanceMinor, expectedBalanceMinor);

        return new AccountReconciliationResponse(
                account.getId(),
                account.getCurrencyCode(),
                account.getOpeningBalanceMinor(),
                storedBalanceMinor,
                ledgerDeltaMinor,
                expectedBalanceMinor,
                discrepancyMinor,
                discrepancyMinor == 0L,
                activeTxCount,
                adjustmentCount == null ? 0L : adjustmentCount);
    }

    private AccountAdjustmentResponse applyAdjustment(
            String ownerId, String accountId, AdjustAccountBalanceRequest request) {
        if (request == null || request.targetBalanceMinor() == null) {
            throw new IllegalArgumentException("Target balance in minor units is required");
        }
        String reason = request.reason() == null ? "" : request.reason().trim();
        if (reason.isEmpty() || reason.length() > 1000) {
            throw new IllegalArgumentException("Adjustment reason must contain 1 to 1000 characters");
        }

        AccountEntity account = accountRepository.findForUpdate(accountId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found"));
        if (account.getStatus() != AccountStatus.ACTIVE) {
            throw new ConflictException("Balance adjustments can only be applied to active accounts");
        }

        long previousBalanceMinor = account.getCurrentBalanceMinor();
        long newBalanceMinor = request.targetBalanceMinor();
        long deltaMinor;
        try {
            deltaMinor = Math.subtractExact(newBalanceMinor, previousBalanceMinor);
        } catch (ArithmeticException ex) {
            throw new IllegalArgumentException("Balance adjustment delta exceeds supported range", ex);
        }
        if (deltaMinor == 0L) {
            throw new IllegalArgumentException("Target balance already matches current balance");
        }
        if (deltaMinor == Long.MIN_VALUE) {
            throw new IllegalArgumentException("Balance adjustment delta exceeds supported range");
        }

        String adjustmentType = resolveAdjustmentType(request.adjustmentType(), deltaMinor);
        String timezoneId = (request.timezoneId() == null || request.timezoneId().isBlank())
                ? "UTC" : request.timezoneId().trim();
        Instant occurredAtUtc = request.occurredAtUtc() != null ? request.occurredAtUtc() : Instant.now();
        ZoneId zoneId;
        try {
            zoneId = ZoneId.of(timezoneId);
        } catch (java.time.DateTimeException ex) {
            throw new IllegalArgumentException("timezoneId must be a valid time zone", ex);
        }
        LocalDate localDate = request.localDate() != null
                ? request.localDate()
                : occurredAtUtc.atZone(zoneId).toLocalDate();

        TransactionType txType = deltaMinor > 0 ? TransactionType.ADJUSTMENT : TransactionType.REVERSAL;
        long amountMinor = Math.abs(deltaMinor);
        String adjustmentId = UUID.randomUUID().toString();
        String txId = UUID.randomUUID().toString();

        // Create the ledger transaction first (which locks and updates current_balance_minor atomically).
        TransactionResponse tx = transactionService.createWithId(ownerId, txId, new CreateTransactionRequest(
                txType,
                accountId,
                null,
                null,
                amountMinor,
                account.getCurrencyCode(),
                occurredAtUtc,
                localDate,
                timezoneId,
                "Balance Adjustment",
                "Account Adjustment",
                "adjustment",
                "acc-adj:" + adjustmentId,
                TransactionStatus.COMPLETED,
                reason));

        // Refresh account from DB so Hibernate reflects the new balance written by TransactionService.
        entityManager.refresh(account);

        AccountAdjustmentEntity adjustment = new AccountAdjustmentEntity(
                adjustmentId,
                ownerId,
                accountId,
                tx.id(),
                previousBalanceMinor,
                newBalanceMinor,
                deltaMinor,
                account.getCurrencyCode(),
                adjustmentType,
                reason);
        AccountAdjustmentEntity saved = adjustmentRepository.saveAndFlush(adjustment);
        auditLogService.record(ownerId, null, "account_adjustment", saved.getId(), "create");
        changeCapture.upsert(ownerId, "account", account.getId(), AccountService.toResponse(account));
        return toResponse(saved);
    }

    private static String resolveAdjustmentType(String rawType, long deltaMinor) {
        if (rawType == null || rawType.isBlank()) {
            return deltaMinor > 0 ? "increase" : "decrease";
        }
        String normalized = rawType.trim().toLowerCase(Locale.ROOT);
        if (!VALID_ADJUSTMENT_TYPES.contains(normalized)) {
            throw new IllegalArgumentException("Adjustment type must be increase, decrease, or correction");
        }
        if ("increase".equals(normalized) && deltaMinor < 0) {
            throw new IllegalArgumentException("Adjustment type 'increase' requires a positive delta");
        }
        if ("decrease".equals(normalized) && deltaMinor > 0) {
            throw new IllegalArgumentException("Adjustment type 'decrease' requires a negative delta");
        }
        return normalized;
    }

    private static AccountAdjustmentResponse toResponse(AccountAdjustmentEntity entity) {
        return new AccountAdjustmentResponse(
                entity.getId(),
                entity.getAccountId(),
                entity.getTransactionId(),
                entity.getPreviousBalanceMinor(),
                entity.getNewBalanceMinor(),
                entity.getAdjustmentDeltaMinor(),
                entity.getCurrencyCode(),
                entity.getAdjustmentType(),
                entity.getReason(),
                entity.getCreatedAt());
    }
}
