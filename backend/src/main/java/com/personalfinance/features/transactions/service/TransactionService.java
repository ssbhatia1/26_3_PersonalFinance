package com.personalfinance.features.transactions.service;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.common.idempotency.RestCreateIdempotencyService;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import com.personalfinance.features.categories.entity.CategoryEntity;
import com.personalfinance.features.categories.entity.CategoryType;
import com.personalfinance.features.categories.repository.CategoryRepository;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.dto.TransactionResponse;
import com.personalfinance.features.transactions.dto.UpdateTransactionRequest;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import jakarta.persistence.EntityManager;
import jakarta.persistence.Query;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

@Service
public class TransactionService {
    private final TransactionRepository transactionRepository;
    private final CategoryRepository categoryRepository;
    private final EntityManager entityManager;
    private final AuditLogService auditLogService;
    private final SyncChangeCaptureService changeCapture;
    private final RestCreateIdempotencyService idempotency;

    public TransactionService(TransactionRepository transactionRepository, CategoryRepository categoryRepository,
                              EntityManager entityManager, AuditLogService auditLogService,
                              SyncChangeCaptureService changeCapture, RestCreateIdempotencyService idempotency) {
        this.transactionRepository = transactionRepository;
        this.categoryRepository = categoryRepository;
        this.entityManager = entityManager;
        this.auditLogService = auditLogService;
        this.changeCapture = changeCapture;
        this.idempotency = idempotency;
    }

    @Transactional
    public TransactionResponse create(String ownerId, CreateTransactionRequest request) {
        return createWithId(ownerId, UUID.randomUUID().toString(), request);
    }

    @Transactional
    public TransactionResponse create(String ownerId, CreateTransactionRequest request, String idempotencyKey) {
        return idempotency.execute(ownerId, "transaction_create", idempotencyKey, request,
                TransactionResponse.class,
                () -> createWithId(ownerId, UUID.randomUUID().toString(), request));
    }

    @Transactional
    public TransactionResponse createWithId(String ownerId, String transactionId, CreateTransactionRequest request) {
        validateRequest(request.type(), request.sourceAccountId(), request.destinationAccountId(),
                request.amountMinor(), request.currencyCode(), request.occurredAtUtc(),
                request.localDate(), request.timezoneId());
        List<String> accountIds = accountIds(request.sourceAccountId(), request.destinationAccountId());
        Map<String, AccountSnapshot> accounts = lockAccounts(ownerId, accountIds);
        validateAccounts(accounts, accountIds, request.currencyCode());
        validateCategory(ownerId, request.categoryId(), request.type());

        TransactionStatus status = request.status() == null ? TransactionStatus.COMPLETED : request.status();
        TransactionEntity transaction = new TransactionEntity(transactionId, ownerId,
                request.sourceAccountId(), request.destinationAccountId(), normalize(request.categoryId()),
                request.type(), request.amountMinor(), request.currencyCode(), request.occurredAtUtc(),
                request.localDate(), request.timezoneId(), request.description(), trimToNull(request.payeePayer()),
                trimToNull(request.paymentMethod()), trimToNull(request.referenceNumber()), status, request.notes());
        TransactionEntity saved = transactionRepository.saveAndFlush(transaction);
        applyBalanceChanges(ownerId, deltaFor(saved), accounts);
        auditLogService.record(ownerId, null, "transaction", saved.getId(), "create");
        TransactionResponse response = response(saved);
        changeCapture.upsert(ownerId, "transaction", saved.getId(), response);
        return response;
    }

    @Transactional(readOnly = true)
    public List<TransactionResponse> list(String ownerId) {
        return transactionRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc(ownerId)
                .stream().map(TransactionService::response).toList();
    }

    @Transactional(readOnly = true)
    public List<TransactionResponse> listFiltered(
            String ownerId,
            String type,
            String accountId,
            String categoryId,
            java.time.LocalDate startDate,
            java.time.LocalDate endDate,
            String search,
            Integer limit) {
        if (startDate != null && endDate != null && endDate.isBefore(startDate)) {
            throw new IllegalArgumentException("endDate must not precede startDate");
        }
        String normalizedType = normalize(type);
        String normalizedAccount = normalize(accountId);
        String normalizedCategory = normalize(categoryId);
        String normalizedSearch = normalize(search) == null ? null : search.trim().toLowerCase(java.util.Locale.ROOT);
        int maxResults = limit == null ? Integer.MAX_VALUE : Math.max(1, Math.min(limit, 500));

        return transactionRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc(ownerId)
                .stream()
                .filter(t -> normalizedType == null || t.getType().value().equalsIgnoreCase(normalizedType))
                .filter(t -> normalizedAccount == null
                        || normalizedAccount.equals(t.getSourceAccountId())
                        || normalizedAccount.equals(t.getDestinationAccountId()))
                .filter(t -> normalizedCategory == null || normalizedCategory.equals(t.getCategoryId()))
                .filter(t -> startDate == null || (t.getLocalDate() != null && !t.getLocalDate().isBefore(startDate)))
                .filter(t -> endDate == null || (t.getLocalDate() != null && !t.getLocalDate().isAfter(endDate)))
                .filter(t -> normalizedSearch == null
                        || (t.getDescription() != null && t.getDescription().toLowerCase(java.util.Locale.ROOT).contains(normalizedSearch))
                        || (t.getPayeePayer() != null && t.getPayeePayer().toLowerCase(java.util.Locale.ROOT).contains(normalizedSearch))
                        || (t.getNotes() != null && t.getNotes().toLowerCase(java.util.Locale.ROOT).contains(normalizedSearch)))
                .limit(maxResults)
                .map(TransactionService::response)
                .toList();
    }

    @Transactional(readOnly = true)
    public TransactionResponse get(String ownerId, String id) { return response(find(ownerId, id)); }

    @Transactional
    public TransactionResponse update(String ownerId, String id, UpdateTransactionRequest request) {
        TransactionEntity transaction = transactionRepository.findForUpdate(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Transaction not found"));
        validateRequest(request.type(), request.sourceAccountId(), request.destinationAccountId(),
                request.amountMinor(), request.currencyCode(), request.occurredAtUtc(),
                request.localDate(), request.timezoneId());
        LinkedHashSet<String> accountIds = new LinkedHashSet<>(accountIds(
                transaction.getSourceAccountId(), transaction.getDestinationAccountId()));
        accountIds.addAll(accountIds(request.sourceAccountId(), request.destinationAccountId()));
        Map<String, AccountSnapshot> accounts = lockAccounts(ownerId, new ArrayList<>(accountIds));
        validateAccounts(accounts, accountIds(request.sourceAccountId(), request.destinationAccountId()),
                request.currencyCode());
        validateCategory(ownerId, request.categoryId(), request.type());

        Map<String, Long> deltas = negate(deltaFor(transaction));
        merge(deltas, deltaFor(request.type(), request.status(), request.sourceAccountId(),
                request.destinationAccountId(), request.amountMinor()));
        transaction.update(request.sourceAccountId(), request.destinationAccountId(), normalize(request.categoryId()),
                request.type(), request.amountMinor(), request.currencyCode(), request.occurredAtUtc(),
                request.localDate(), request.timezoneId(), request.description(), trimToNull(request.payeePayer()),
                trimToNull(request.paymentMethod()), trimToNull(request.referenceNumber()), request.status(), request.notes());
        TransactionEntity saved = transactionRepository.saveAndFlush(transaction);
        applyBalanceChanges(ownerId, deltas, accounts);
        auditLogService.record(ownerId, null, "transaction", saved.getId(), "update");
        TransactionResponse response = response(saved);
        changeCapture.upsert(ownerId, "transaction", saved.getId(), response);
        return response;
    }

    @Transactional
    public void delete(String ownerId, String id) {
        TransactionEntity transaction = transactionRepository.findForUpdate(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Transaction not found"));
        Map<String, Long> deltas = negate(deltaFor(transaction));
        Map<String, AccountSnapshot> accounts = deltas.isEmpty()
                ? Map.of() : lockAccounts(ownerId, new ArrayList<>(deltas.keySet()));
        transaction.softDelete(Instant.now());
        transactionRepository.saveAndFlush(transaction);
        applyBalanceChanges(ownerId, deltas, accounts);
        auditLogService.record(ownerId, null, "transaction", id, "delete");
        changeCapture.tombstone(ownerId, "transaction", id);
    }

    private TransactionEntity find(String ownerId, String id) {
        return transactionRepository.findByIdAndOwnerIdAndDeletedAtIsNull(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Transaction not found"));
    }

    private Map<String, AccountSnapshot> lockAccounts(String ownerId, List<String> accountIds) {
        if (accountIds.isEmpty()) return Map.of();
        List<String> ids = accountIds.stream().distinct().sorted(Comparator.naturalOrder()).toList();
        Query query = entityManager.createNativeQuery("""
                select id, currency_code, status, current_balance_minor, (deleted_at is null)
                from accounts where owner_id = :ownerId and id in (:ids) order by id for update
                """);
        query.setParameter("ownerId", ownerId);
        query.setParameter("ids", ids);
        List<?> rows = query.getResultList();
        Map<String, AccountSnapshot> snapshots = new HashMap<>();
        for (Object row : rows) {
            Object[] columns = (Object[]) row;
            snapshots.put((String) columns[0], new AccountSnapshot((String) columns[1], (String) columns[2],
                    ((Number) columns[3]).longValue(), (Boolean) columns[4]));
        }
        if (snapshots.size() != ids.size()) {
            throw new ResourceNotFoundException("Account not found for this user");
        }
        return snapshots;
    }

    private static void validateAccounts(Map<String, AccountSnapshot> accounts, List<String> requestedIds,
                                         String currencyCode) {
        for (String id : requestedIds) {
            AccountSnapshot account = accounts.get(id);
            if (!account.active()) throw new ResourceNotFoundException("Account not found for this user");
            if (!"active".equals(account.status())) {
                throw new ConflictException("Transactions can only use active accounts");
            }
            if (!currencyCode.equals(account.currencyCode())) {
                throw new IllegalArgumentException("Transaction currency must match each account currency");
            }
        }
    }

    private void validateCategory(String ownerId, String categoryId, TransactionType transactionType) {
        String normalized = normalize(categoryId);
        if (normalized == null) return;
        CategoryEntity category = categoryRepository.findByIdAndOwnerIdAndDeletedAtIsNull(normalized, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Category not found for this user"));
        if (category.getDeletedAt() != null) throw new ResourceNotFoundException("Category not found for this user");
        if (transactionType == TransactionType.INCOME && category.getType() != CategoryType.INCOME) {
            throw new IllegalArgumentException("Income transactions must use an income category");
        }
        if (transactionType == TransactionType.EXPENSE && category.getType() != CategoryType.EXPENSE) {
            throw new IllegalArgumentException("Expense transactions must use an expense category");
        }
    }

    private void applyBalanceChanges(String ownerId, Map<String, Long> deltas,
                                     Map<String, AccountSnapshot> snapshots) {
        for (Map.Entry<String, Long> entry : deltas.entrySet()) {
            if (entry.getValue() == 0) continue;
            AccountSnapshot old = snapshots.get(entry.getKey());
            long next = Math.addExact(old.balanceMinor(), entry.getValue());
            entityManager.createNativeQuery("""
                    update accounts set current_balance_minor = :balance, updated_at = current_timestamp
                    where owner_id = :ownerId and id = :accountId
                    """)
                    .setParameter("balance", next)
                    .setParameter("ownerId", ownerId)
                    .setParameter("accountId", entry.getKey())
                    .executeUpdate();
        }
    }

    private static void validateRequest(TransactionType type, String sourceId, String destinationId,
                                        Long amount, String currency, Instant occurredAtUtc,
                                        LocalDate localDate, String timezoneId) {
        if (amount == null || amount <= 0) throw new IllegalArgumentException("Amount must be greater than zero");
        boolean transfer = type == TransactionType.TRANSFER;
        if (transfer && (destinationId == null || destinationId.isBlank())) {
            throw new IllegalArgumentException("Transfer requires a destination account");
        }
        if (!transfer && destinationId != null && !destinationId.isBlank()) {
            throw new IllegalArgumentException("Only transfers may have a destination account");
        }
        if (transfer && sourceId.equals(destinationId)) {
            throw new IllegalArgumentException("Transfer source and destination must differ");
        }
        if (currency == null || !currency.matches("[A-Z]{3}")) {
            throw new IllegalArgumentException("Currency code must contain three uppercase letters");
        }
        try {
            LocalDate expected = occurredAtUtc.atZone(ZoneId.of(timezoneId)).toLocalDate();
            if (!expected.equals(localDate)) {
                throw new IllegalArgumentException("Local date must match occurredAtUtc in timezoneId");
            }
        } catch (java.time.DateTimeException ex) {
            throw new IllegalArgumentException("timezoneId must be a valid time zone", ex);
        }
    }

    public static Map<String, Long> deltaFor(TransactionEntity transaction) {
        return deltaFor(transaction.getType(), transaction.getStatus(), transaction.getSourceAccountId(),
                transaction.getDestinationAccountId(), transaction.getAmountMinor());
    }

    public static Map<String, Long> deltaFor(TransactionType type, TransactionStatus status,
                                             String sourceId, String destinationId, long amount) {
        Map<String, Long> deltas = new HashMap<>();
        if (status != TransactionStatus.COMPLETED) return deltas;
        switch (type) {
            case INCOME, REFUND, ADJUSTMENT -> deltas.put(sourceId, amount);
            case EXPENSE, REVERSAL -> deltas.put(sourceId, Math.negateExact(amount));
            case TRANSFER -> {
                deltas.put(sourceId, Math.negateExact(amount));
                deltas.put(destinationId, amount);
            }
        }
        return deltas;
    }

    private static Map<String, Long> negate(Map<String, Long> input) {
        Map<String, Long> result = new HashMap<>();
        input.forEach((id, delta) -> result.put(id, Math.negateExact(delta)));
        return result;
    }

    private static void merge(Map<String, Long> target, Map<String, Long> additions) {
        additions.forEach((id, delta) -> target.merge(id, delta, Math::addExact));
    }

    private static List<String> accountIds(String source, String destination) {
        Set<String> ids = new HashSet<>();
        ids.add(source);
        if (destination != null && !destination.isBlank()) ids.add(destination);
        return new ArrayList<>(ids);
    }

    private static String normalize(String value) { return value == null || value.isBlank() ? null : value.trim(); }
    private static String trimToNull(String value) { return value == null || value.isBlank() ? null : value.trim(); }

    private static TransactionResponse response(TransactionEntity t) {
        return new TransactionResponse(t.getId(), t.getSourceAccountId(), t.getDestinationAccountId(),
                t.getCategoryId(), t.getType(), t.getAmountMinor(), t.getCurrencyCode(), t.getOccurredAtUtc(),
                t.getLocalDate(), t.getTimezoneId(), t.getDescription(), t.getPayeePayer(), t.getPaymentMethod(),
                t.getReferenceNumber(), t.getStatus(), t.getNotes(), t.isReconciled(), t.getCreatedAt(), t.getUpdatedAt());
    }

    private record AccountSnapshot(String currencyCode, String status, long balanceMinor, boolean active) { }
}
