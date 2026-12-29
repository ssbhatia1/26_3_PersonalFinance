package com.personalfinance.features.synchronization.service;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.IdempotencyKeyReuseException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.dto.CreateAccountRequest;
import com.personalfinance.features.accounts.dto.UpdateAccountRequest;
import com.personalfinance.features.accounts.service.AccountService;
import com.personalfinance.features.authentication.repository.DeviceRepository;
import com.personalfinance.features.categories.dto.CreateCategoryRequest;
import com.personalfinance.features.categories.dto.UpdateCategoryRequest;
import com.personalfinance.features.categories.service.CategoryService;
import com.personalfinance.features.budgets.dto.CreateBudgetRequest;
import com.personalfinance.features.budgets.dto.UpdateBudgetRequest;
import com.personalfinance.features.budgets.service.BudgetService;
import com.personalfinance.features.loans.dto.CreateLoanRequest;
import com.personalfinance.features.loans.dto.UpdateLoanRequest;
import com.personalfinance.features.loans.service.LoanService;
import com.personalfinance.features.loans.dto.CreateLoanRepaymentRequest;
import com.personalfinance.features.loans.dto.UpdateLoanRepaymentRequest;
import com.personalfinance.features.loans.service.LoanRepaymentService;
import com.personalfinance.features.recurringtransactions.dto.CreateRecurringTransactionRequest;
import com.personalfinance.features.recurringtransactions.dto.UpdateRecurringTransactionRequest;
import com.personalfinance.features.recurringtransactions.service.RecurringTransactionService;
import com.personalfinance.features.financialgoals.dto.CreateFinancialGoalRequest;
import com.personalfinance.features.financialgoals.dto.UpdateFinancialGoalRequest;
import com.personalfinance.features.financialgoals.service.FinancialGoalService;
import com.personalfinance.features.investments.dto.CreateInvestmentRequest;
import com.personalfinance.features.investments.dto.UpdateInvestmentRequest;
import com.personalfinance.features.investments.service.InvestmentService;
import com.personalfinance.features.synchronization.dto.SyncOperation;
import com.personalfinance.features.synchronization.dto.SyncPullResponse;
import com.personalfinance.features.synchronization.dto.SyncPushRequest;
import com.personalfinance.features.synchronization.dto.SyncPushResponse;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.dto.UpdateTransactionRequest;
import com.personalfinance.features.transactions.service.TransactionService;
import jakarta.persistence.EntityManager;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.transaction.annotation.Transactional;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.security.MessageDigest;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.Set;
import java.util.UUID;

@Service
public class SyncService {
    private static final Logger LOGGER = LoggerFactory.getLogger(SyncService.class);
    private final ObjectMapper mapper;
    private final JdbcTemplate jdbc;
    private final EntityManager entityManager;
    private final DeviceRepository devices;
    private final AccountService accounts;
    private final CategoryService categories;
    private final TransactionService transactions;
    private final BudgetService budgets;
    private final LoanService loans;
    private final LoanRepaymentService loanRepayments;
    private final RecurringTransactionService recurringTransactions;
    private final FinancialGoalService financialGoals;
    private final InvestmentService investments;
    private final TransactionTemplate operationTransaction;

    public SyncService(ObjectMapper mapper, JdbcTemplate jdbc, EntityManager entityManager,
                       DeviceRepository devices, AccountService accounts,
                       CategoryService categories, TransactionService transactions, BudgetService budgets,
                       LoanService loans, LoanRepaymentService loanRepayments,
                       RecurringTransactionService recurringTransactions,
                       FinancialGoalService financialGoals, InvestmentService investments,
                       PlatformTransactionManager transactionManager) {
        this.mapper = mapper; this.jdbc = jdbc; this.entityManager = entityManager;
        this.devices = devices; this.accounts = accounts;
        this.categories = categories; this.transactions = transactions;
        this.budgets = budgets;
        this.loans = loans;
        this.loanRepayments = loanRepayments;
        this.recurringTransactions = recurringTransactions;
        this.financialGoals = financialGoals;
        this.investments = investments;
        this.operationTransaction = new TransactionTemplate(transactionManager);
        this.operationTransaction.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
    }

    public SyncPushResponse push(String ownerId, String deviceId, SyncPushRequest request) {
        if (deviceId == null || deviceId.isBlank()) {
            throw new IllegalArgumentException("X-Device-Id is required");
        }
        requireActiveDevice(ownerId, deviceId);
        List<SyncPushResponse.Result> results = new ArrayList<>();
        for (SyncOperation operation : request.operations()) {
            try {
                SyncPushResponse.Result result = operationTransaction.execute(status -> {
                    requireActiveDevice(ownerId, deviceId);
                    return apply(ownerId, deviceId, operation);
                });
                results.add(result);
            } catch (IdempotencyKeyReuseException ex) {
                throw ex;
            } catch (ConflictException ex) {
                results.add(new SyncPushResponse.Result(operation.idempotencyKey(), "conflict", 0,
                        currentRevision(ownerId, operation), "CONFLICT", "The server record changed or the idempotency key was reused."));
            } catch (IllegalArgumentException | ResourceNotFoundException | DataIntegrityViolationException ex) {
                results.add(new SyncPushResponse.Result(operation.idempotencyKey(), "rejected", 0, null,
                        "INVALID_OPERATION", "The operation was invalid or references unavailable data."));
            } catch (RuntimeException ex) {
                LOGGER.warn("Sync operation failed ({})", ex.getClass().getSimpleName());
                results.add(new SyncPushResponse.Result(operation.idempotencyKey(), "rejected", 0, null,
                        "INTERNAL_ERROR", "Operation could not be applied; retry safely."));
            }
        }
        return new SyncPushResponse(results);
    }

    @Transactional(readOnly = true)
    public SyncPullResponse pull(String ownerId, long cursor, int limit) {
        return pull(ownerId, null, cursor, limit);
    }

    @Transactional(readOnly = true)
    public SyncPullResponse pull(String ownerId, String deviceId, long cursor, int limit) {
        if (cursor < 0) {
            throw new IllegalArgumentException("Cursor must not be negative");
        }
        if (deviceId != null && !deviceId.isBlank()) {
            requireActiveDevice(ownerId, deviceId);
        }
        int bounded = Math.min(Math.max(limit, 1), 200);
        List<SyncPullResponse.Change> fetched = jdbc.query("""
                select server_revision, entity_type, entity_id, operation, payload_version,
                       payload_json::text, occurred_at_utc
                from sync_change_log where owner_id = ? and server_revision > ?
                order by server_revision asc limit ?
                """, ps -> { ps.setString(1, ownerId); ps.setLong(2, cursor); ps.setInt(3, bounded + 1); },
                (rs, row) -> new SyncPullResponse.Change(rs.getLong(1), rs.getString(2), rs.getString(3),
                        rs.getString(4), rs.getInt(5), parse(rs.getString(6)), rs.getTimestamp(7).toInstant()));
        boolean hasMore = fetched.size() > bounded;
        List<SyncPullResponse.Change> changes = hasMore ? fetched.subList(0, bounded) : fetched;
        long next = changes.isEmpty() ? cursor : changes.getLast().serverRevision();
        return new SyncPullResponse(changes, next, hasMore);
    }

    private SyncPushResponse.Result apply(String ownerId, String deviceId, SyncOperation op) {
        if (op.payloadVersion() != 1) {
            throw new IllegalArgumentException("Unsupported sync payload version");
        }
        if (!Set.of("category", "account", "transaction").contains(op.entityType())) {
            throw new IllegalArgumentException("Unsupported sync entity type: " + op.entityType());
        }
        if (!Set.of("create", "update", "delete").contains(op.operation())) {
            throw new IllegalArgumentException("Unsupported sync operation: " + op.operation());
        }
        if ("create".equals(op.operation()) && op.baseRevision() != 0) {
            throw new IllegalArgumentException("Create operations must use baseRevision 0");
        }
        lock(ownerId, "idempotency:" + op.idempotencyKey());
        // A key identifies the complete mutation, not only its entity payload. Including
        // operation metadata prevents replaying a create receipt as another entity or op.
        byte[] hash = hash(mapper.valueToTree(op));
        String[] existing = jdbc.query("select encode(payload_sha256, 'hex'), response_json::text from sync_receipts where owner_id = ? and idempotency_key = ?",
                ps -> { ps.setString(1, ownerId); ps.setString(2, op.idempotencyKey()); }, rs -> rs.next() ? new String[]{rs.getString(1), rs.getString(2)} : null);
        if (existing != null) {
            if (!HexFormat.of().formatHex(hash).equalsIgnoreCase(existing[0])) {
                throw new IdempotencyKeyReuseException();
            }
            try {
                SyncPushResponse.Result prior = mapper.readValue(existing[1], SyncPushResponse.Result.class);
                return new SyncPushResponse.Result(
                        prior.idempotencyKey(), "duplicate", prior.serverRevision(), prior.currentRevision());
            }
            catch (Exception ex) { throw new IllegalStateException("Invalid idempotency receipt", ex); }
        }
        lock(ownerId, "entity:" + op.entityType() + ":" + op.entityId());
        EntityState state = entityState(op.entityType(), op.entityId(), ownerId);
        if ("create".equals(op.operation()) && state.exists()) {
            return new SyncPushResponse.Result(op.idempotencyKey(), "conflict", 0, state.serverRevision());
        }
        if (!"create".equals(op.operation()) && (!state.exists() || state.serverRevision() != op.baseRevision()
                || (state.deleted() && "update".equals(op.operation())))) {
            return new SyncPushResponse.Result(op.idempotencyKey(), "conflict", 0, state.serverRevision());
        }
        if ("delete".equals(op.operation()) && state.deleted()) {
            // Tombstone already recorded at expected revision; preserve idempotent behavior.
            long revision = state.serverRevision();
            return recordReceiptAndResult(ownerId, deviceId, op, hash, revision);
        }
        try {
            applyEntity(ownerId, op);
            entityManager.flush();
        } catch (ConflictException ex) {
            return new SyncPushResponse.Result(op.idempotencyKey(), "conflict", 0, state.serverRevision());
        }
        long revision = entityState(op.entityType(), op.entityId(), ownerId).serverRevision();
        if (revision <= state.serverRevision()) {
            throw new IllegalStateException("Entity mutation did not publish a new sync revision");
        }
        return recordReceiptAndResult(ownerId, deviceId, op, hash, revision);
    }

    private SyncPushResponse.Result recordReceiptAndResult(
            String ownerId, String deviceId, SyncOperation op, byte[] hash, long revision) {
        SyncPushResponse.Result result = new SyncPushResponse.Result(op.idempotencyKey(), "applied", revision, null);
        String responseJson;
        try { responseJson = mapper.writeValueAsString(result); } catch (Exception ex) { throw new IllegalStateException(ex); }
        jdbc.update(connection -> {
            var ps = connection.prepareStatement("insert into sync_receipts(id, owner_id, device_id, idempotency_key, payload_sha256, entity_type, entity_id, applied_revision, response_json) values (?, ?, ?, ?, ?, ?, ?, ?, cast(? as jsonb))");
            ps.setString(1, UUID.randomUUID().toString()); ps.setString(2, ownerId); ps.setString(3, deviceId);
            ps.setString(4, op.idempotencyKey()); ps.setBytes(5, hash); ps.setString(6, op.entityType());
            ps.setString(7, op.entityId()); ps.setLong(8, revision); ps.setString(9, responseJson); return ps;
        });
        return result;
    }

    private void applyEntity(String ownerId, SyncOperation op) {
        try {
            switch (op.entityType()) {
                case "category" -> { if ("create".equals(op.operation())) categories.createWithId(ownerId, op.entityId(), mapper.treeToValue(op.payload(), CreateCategoryRequest.class)); else if ("update".equals(op.operation())) categories.update(ownerId, op.entityId(), mapper.treeToValue(op.payload(), UpdateCategoryRequest.class)); else categories.delete(ownerId, op.entityId()); }
                case "account" -> { if ("create".equals(op.operation())) accounts.createWithId(ownerId, op.entityId(), mapper.treeToValue(op.payload(), CreateAccountRequest.class)); else if ("update".equals(op.operation())) accounts.update(ownerId, op.entityId(), mapper.treeToValue(op.payload(), UpdateAccountRequest.class)); else accounts.delete(ownerId, op.entityId()); }
                case "transaction" -> { if ("create".equals(op.operation())) transactions.createWithId(ownerId, op.entityId(), mapper.treeToValue(op.payload(), CreateTransactionRequest.class)); else if ("update".equals(op.operation())) transactions.update(ownerId, op.entityId(), mapper.treeToValue(op.payload(), UpdateTransactionRequest.class)); else transactions.delete(ownerId, op.entityId()); }
                case "budget" -> { if ("create".equals(op.operation())) budgets.create(ownerId, op.entityId(), mapper.treeToValue(op.payload(), CreateBudgetRequest.class)); else if ("update".equals(op.operation())) budgets.update(ownerId, op.entityId(), mapper.treeToValue(op.payload(), UpdateBudgetRequest.class)); else budgets.delete(ownerId, op.entityId()); }
                case "loan" -> { if ("create".equals(op.operation())) loans.create(ownerId, op.entityId(), mapper.treeToValue(op.payload(), CreateLoanRequest.class)); else if ("update".equals(op.operation())) loans.update(ownerId, op.entityId(), mapper.treeToValue(op.payload(), UpdateLoanRequest.class)); else loans.delete(ownerId, op.entityId()); }
                case "loan_repayment" -> { if ("create".equals(op.operation())) loanRepayments.create(ownerId, op.payload().path("loanId").asText(), op.payload().path("idempotencyKey").asText(), mapper.treeToValue(op.payload(), CreateLoanRepaymentRequest.class)); else if ("update".equals(op.operation())) loanRepayments.update(ownerId, op.payload().path("loanId").asText(), op.entityId(), mapper.treeToValue(op.payload(), UpdateLoanRepaymentRequest.class)); else loanRepayments.cancel(ownerId, op.payload().path("loanId").asText(), op.entityId()); }
                case "recurring_transaction" -> { if ("create".equals(op.operation())) recurringTransactions.create(ownerId, op.entityId(), mapper.treeToValue(op.payload(), CreateRecurringTransactionRequest.class)); else if ("update".equals(op.operation())) recurringTransactions.update(ownerId, op.entityId(), mapper.treeToValue(op.payload(), UpdateRecurringTransactionRequest.class)); else recurringTransactions.cancel(ownerId, op.entityId()); }
                case "financial_goal" -> { if ("create".equals(op.operation())) financialGoals.create(ownerId, op.entityId(), mapper.treeToValue(op.payload(), CreateFinancialGoalRequest.class)); else if ("update".equals(op.operation())) financialGoals.update(ownerId, op.entityId(), mapper.treeToValue(op.payload(), UpdateFinancialGoalRequest.class)); else financialGoals.delete(ownerId, op.entityId()); }
                case "investment" -> { if ("create".equals(op.operation())) investments.create(ownerId, op.entityId(), mapper.treeToValue(op.payload(), CreateInvestmentRequest.class)); else if ("update".equals(op.operation())) investments.update(ownerId, op.entityId(), mapper.treeToValue(op.payload(), UpdateInvestmentRequest.class)); else investments.delete(ownerId, op.entityId()); }
                default -> throw new IllegalArgumentException("Unsupported sync entity type: " + op.entityType());
            }
        } catch (ConflictException | ResourceNotFoundException ex) {
            throw ex;
        } catch (IllegalArgumentException ex) {
            throw ex;
        } catch (Exception ex) {
            throw new IllegalArgumentException("Invalid sync operation payload", ex);
        }
    }

    private void requireActiveDevice(String ownerId, String deviceId) {
        devices.findByIdAndOwnerId(deviceId, ownerId).filter(d -> d.getRevokedAt() == null)
                .orElseThrow(() -> new IllegalArgumentException("Device is not active for this user"));
    }

    private EntityState entityState(String type, String id, String owner) {
        return jdbc.query("select server_revision, (deleted_at is not null) from " + table(type) + " where owner_id = ? and id = ? for update",
                ps -> { ps.setString(1, owner); ps.setString(2, id); },
                rs -> rs.next() ? new EntityState(true, rs.getLong(1), rs.getBoolean(2)) : new EntityState(false, 0L, false));
    }

    private long currentRevision(String ownerId, SyncOperation operation) {
        if (!Set.of("category", "account", "transaction", "budget", "loan", "loan_repayment",
                "recurring_transaction", "financial_goal", "investment").contains(operation.entityType())) {
            return 0L;
        }
        return entityState(operation.entityType(), operation.entityId(), ownerId).serverRevision();
    }

    private void lock(String ownerId, String key) {
        jdbc.query("select pg_advisory_xact_lock(hashtextextended(?, 0))",
                ps -> ps.setString(1, ownerId + ":" + key), rs -> {
                    while (rs.next()) { /* consume advisory-lock result row */ }
                    return null;
                });
    }

    private record EntityState(boolean exists, long serverRevision, boolean deleted) { }
    private static String table(String type) { return switch (type) {
        case "category" -> "categories";
        case "account" -> "accounts";
        case "transaction" -> "transactions";
        case "budget" -> "budgets";
        case "loan" -> "loans";
        case "loan_repayment" -> "loan_repayments";
        case "recurring_transaction" -> "recurring_transactions";
        case "financial_goal" -> "financial_goals";
        case "investment" -> "investments";
        default -> throw new IllegalArgumentException("Unsupported sync entity type: " + type);
    }; }
    private JsonNode parse(String value) { try { return value == null ? null : mapper.readTree(value); } catch (Exception ex) { throw new IllegalStateException(ex); } }
    private byte[] jsonBytes(JsonNode node) { try { return mapper.writeValueAsBytes(node); } catch (Exception ex) { throw new IllegalStateException(ex); } }
    private byte[] hash(JsonNode node) { try { return MessageDigest.getInstance("SHA-256").digest(jsonBytes(node)); } catch (Exception ex) { throw new IllegalStateException(ex); } }

    @Transactional(readOnly = true)
    public java.util.Map<String, Object> status(String ownerId, String deviceId) {
        devices.findByIdAndOwnerId(deviceId, ownerId).filter(d -> d.getRevokedAt() == null)
                .orElseThrow(() -> new IllegalArgumentException("Device is not active for this user"));
        Integer pending = jdbc.queryForObject("select count(*) from sync_receipts where owner_id = ? and device_id = ?", Integer.class, ownerId, deviceId);
        Long cursor = jdbc.queryForObject("select latest_revision from owner_sync_cursors where owner_id = ?", Long.class, ownerId);
        return java.util.Map.of("deviceId", deviceId, "latestServerRevision", cursor == null ? 0L : cursor,
                "acknowledgedOperations", pending == null ? 0 : pending);
    }

    @Transactional
    public java.util.Map<String, Object> acknowledge(String ownerId, String deviceId, long cursor) {
        if (cursor < 0) throw new IllegalArgumentException("Cursor must not be negative");
        devices.findByIdAndOwnerId(deviceId, ownerId).filter(d -> d.getRevokedAt() == null)
                .orElseThrow(() -> new IllegalArgumentException("Device is not active for this user"));
        Long latest = jdbc.queryForObject("select coalesce(latest_revision, 0) from owner_sync_cursors where owner_id = ?",
                Long.class, ownerId);
        if (latest == null) latest = 0L;
        if (cursor > latest) throw new IllegalArgumentException("Cursor cannot be ahead of the server revision");
        jdbc.update("update devices set last_pulled_revision = greatest(last_pulled_revision, ?) where owner_id = ? and id = ?",
                cursor, ownerId, deviceId);
        return java.util.Map.of("deviceId", deviceId, "acknowledgedCursor", cursor);
    }
}
