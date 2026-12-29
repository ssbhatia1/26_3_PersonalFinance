package com.personalfinance.features.recurringtransactions.service;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.categories.repository.CategoryRepository;
import com.personalfinance.features.recurringtransactions.dto.CreateRecurringTransactionRequest;
import com.personalfinance.features.recurringtransactions.dto.ExecuteRecurringRequest;
import com.personalfinance.features.recurringtransactions.dto.RecurringExecutionResponse;
import com.personalfinance.features.recurringtransactions.dto.RecurringTransactionResponse;
import com.personalfinance.features.recurringtransactions.dto.UpdateRecurringTransactionRequest;
import com.personalfinance.features.recurringtransactions.entity.Frequency;
import com.personalfinance.features.recurringtransactions.entity.RecurringTransactionEntity;
import com.personalfinance.features.recurringtransactions.entity.RecurringType;
import com.personalfinance.features.recurringtransactions.repository.RecurringTransactionRepository;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.service.TransactionService;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import jakarta.persistence.EntityManager;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.Currency;
import java.util.List;
import java.util.UUID;

@Service
public class RecurringTransactionService {
    private static final int MAX_CATCH_UP_PER_CALL = 100;
    private final RecurringTransactionRepository repository;
    private final AccountRepository accountRepository;
    private final CategoryRepository categoryRepository;
    private final TransactionService transactionService;
    private final EntityManager entityManager;
    private final AuditLogService auditLogService;
    private final SyncChangeCaptureService changeCapture;

    public RecurringTransactionService(RecurringTransactionRepository repository,
            AccountRepository accountRepository, CategoryRepository categoryRepository,
            TransactionService transactionService, EntityManager entityManager,
            AuditLogService auditLogService, SyncChangeCaptureService changeCapture) {
        this.repository = repository;
        this.accountRepository = accountRepository;
        this.categoryRepository = categoryRepository;
        this.transactionService = transactionService;
        this.entityManager = entityManager;
        this.auditLogService = auditLogService;
        this.changeCapture = changeCapture;
    }

    @Transactional
    public RecurringTransactionResponse create(String ownerId, CreateRecurringTransactionRequest request) {
        return create(ownerId, UUID.randomUUID().toString(), request);
    }

    @Transactional
    public RecurringTransactionResponse create(String ownerId, String recurringId,
                                               CreateRecurringTransactionRequest request) {
        int count = request.intervalCount() == null ? 1 : request.intervalCount();
        String unit = normalizeUnit(request.intervalUnit() == null ? "months" : request.intervalUnit());
        validate(request.title(), request.sourceAccountId(), request.destinationAccountId(), request.categoryId(),
                request.type(), request.amountMinor(), request.currencyCode(), request.frequency(), count, unit,
                request.startDate(), request.endDate(), request.nextExecutionDate());
        validateReferences(ownerId, request.sourceAccountId(), request.destinationAccountId(),
                request.categoryId(), request.currencyCode());
        RecurringTransactionEntity entity = new RecurringTransactionEntity(recurringId, ownerId,
                request.title().trim(), request.sourceAccountId(), normalize(request.destinationAccountId()),
                normalize(request.categoryId()), request.type(), request.amountMinor(), request.currencyCode(),
                request.frequency(), count, unit, request.startDate(), request.endDate(),
                request.nextExecutionDate(), Boolean.TRUE.equals(request.flexibleAmount()));
        RecurringTransactionEntity saved = repository.save(entity);
        auditLogService.record(ownerId, null, "recurring_transaction", saved.getId(), "create");
        RecurringTransactionResponse result = response(saved);
        changeCapture.upsert(ownerId, "recurring_transaction", saved.getId(), result);
        return result;
    }

    @Transactional(readOnly = true)
    public List<RecurringTransactionResponse> list(String ownerId) {
        return repository.findAllByOwnerIdAndDeletedAtIsNullOrderByNextExecutionDateAsc(ownerId)
                .stream().map(RecurringTransactionService::response).toList();
    }

    @Transactional(readOnly = true)
    public RecurringTransactionResponse get(String ownerId, String id) { return response(find(ownerId, id)); }

    @Transactional
    public RecurringTransactionResponse update(String ownerId, String id,
                                               UpdateRecurringTransactionRequest request) {
        RecurringTransactionEntity schedule = repository.findForUpdate(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Recurring transaction not found"));
        String unit = normalizeUnit(request.intervalUnit());
        validate(request.title(), request.sourceAccountId(), request.destinationAccountId(), request.categoryId(),
                request.type(), request.amountMinor(), request.currencyCode(), request.frequency(),
                request.intervalCount(), unit, request.startDate(), request.endDate(), request.nextExecutionDate());
        validateReferences(ownerId, request.sourceAccountId(), request.destinationAccountId(),
                request.categoryId(), request.currencyCode());
        schedule.update(request.title().trim(), request.sourceAccountId(), normalize(request.destinationAccountId()),
                normalize(request.categoryId()), request.type(), request.amountMinor(), request.currencyCode(),
                request.frequency(), request.intervalCount(), unit, request.startDate(), request.endDate(),
                request.nextExecutionDate(), request.flexibleAmount());
        RecurringTransactionEntity saved = repository.save(schedule);
        auditLogService.record(ownerId, null, "recurring_transaction", id, "update");
        RecurringTransactionResponse result = response(saved);
        changeCapture.upsert(ownerId, "recurring_transaction", id, result);
        return result;
    }

    @Transactional
    public RecurringTransactionResponse pause(String ownerId, String id) {
        RecurringTransactionEntity schedule = findForUpdate(ownerId, id);
        schedule.setActive(false);
        repository.save(schedule);
        auditLogService.record(ownerId, null, "recurring_transaction", id, "pause");
        RecurringTransactionResponse result = response(schedule);
        changeCapture.upsert(ownerId, "recurring_transaction", id, result);
        return result;
    }

    @Transactional
    public RecurringTransactionResponse resume(String ownerId, String id) {
        RecurringTransactionEntity schedule = findForUpdate(ownerId, id);
        if (schedule.getEndDate() != null && schedule.getNextExecutionDate().isAfter(schedule.getEndDate())) {
            throw new ConflictException("Recurring schedule has passed its end date");
        }
        schedule.setActive(true);
        repository.save(schedule);
        auditLogService.record(ownerId, null, "recurring_transaction", id, "resume");
        RecurringTransactionResponse result = response(schedule);
        changeCapture.upsert(ownerId, "recurring_transaction", id, result);
        return result;
    }

    @Transactional
    public void cancel(String ownerId, String id) {
        RecurringTransactionEntity schedule = findForUpdate(ownerId, id);
        schedule.softDelete(Instant.now());
        repository.save(schedule);
        auditLogService.record(ownerId, null, "recurring_transaction", id, "delete");
        changeCapture.tombstone(ownerId, "recurring_transaction", id);
    }

    @Transactional
    public RecurringExecutionResponse processDue(String ownerId, String id, ExecuteRecurringRequest request) {
        return processDue(ownerId, id, request, MAX_CATCH_UP_PER_CALL);
    }

    /**
     * Processes a due schedule using the caller's catch-up bound. The public manual
     * endpoint retains the historical limit; the background scheduler supplies its
     * configured limit. The schedule row is pessimistically locked for the entire
     * transaction, so concurrent scheduler instances cannot generate the same occurrence.
     */
    @Transactional
    public RecurringExecutionResponse processDue(String ownerId, String id, ExecuteRecurringRequest request,
                                                  int maxCatchUpPerCall) {
        if (maxCatchUpPerCall < 1) {
            throw new IllegalArgumentException("maxCatchUpPerCall must be at least 1");
        }
        RecurringTransactionEntity schedule = findForUpdate(ownerId, id);
        LocalDate today = LocalDate.now(ZoneOffset.UTC);
        int generated = 0;
        if (!schedule.isActive() || schedule.getNextExecutionDate().isAfter(today)) {
            return execution(schedule, 0, false, false);
        }
        if (schedule.getEndDate() != null && schedule.getNextExecutionDate().isAfter(schedule.getEndDate())) {
            schedule.deactivate();
            repository.save(schedule);
            return execution(schedule, 0, false, false);
        }
        Long overrideAmount = request == null ? null : request.amountMinor();
        if (schedule.isFlexibleAmount() && overrideAmount == null) {
            return execution(schedule, 0, true, true);
        }

        Instant executionTime = Instant.now();
        int maxCount = schedule.isFlexibleAmount() ? 1 : maxCatchUpPerCall;
        while (schedule.isActive() && !schedule.getNextExecutionDate().isAfter(today) && generated < maxCount) {
            LocalDate dueDate = schedule.getNextExecutionDate();
            if (schedule.getEndDate() != null && dueDate.isAfter(schedule.getEndDate())) {
                schedule.deactivate();
                break;
            }
            PaymentRecordState previous = paymentRecord(ownerId, schedule.getId(), dueDate);
            if (previous == null || !previous.completed()) {
                generateOccurrence(ownerId, schedule, dueDate, overrideAmount == null
                        ? schedule.getAmountMinor() : overrideAmount, executionTime, previous);
                generated++;
            }
            if (schedule.getFrequency() == Frequency.ONCE) {
                schedule.recordExecution(executionTime, dueDate, false);
                break;
            }
            LocalDate nextDate = nextDate(schedule, dueDate);
            boolean remainsActive = schedule.getEndDate() == null || !nextDate.isAfter(schedule.getEndDate());
            schedule.recordExecution(executionTime, nextDate, remainsActive);
        }
        repository.save(schedule);
        if (generated > 0) {
            auditLogService.record(ownerId, null, "recurring_transaction", id, "execute");
        }
        boolean moreDue = schedule.isActive() && !schedule.getNextExecutionDate().isAfter(today);
        return execution(schedule, generated, moreDue, false);
    }

    @Transactional(readOnly = true)
    public List<String> dueScheduleIds(String ownerId) {
        return repository.findDueIds(ownerId, LocalDate.now(ZoneOffset.UTC));
    }

    private void generateOccurrence(String ownerId, RecurringTransactionEntity schedule,
                                    LocalDate dueDate, long amountMinor, Instant executionTime,
                                    PaymentRecordState previous) {
        TransactionType type = TransactionType.fromValue(schedule.getType().value());
        var transaction = transactionService.create(ownerId, new CreateTransactionRequest(type, schedule.getSourceAccountId(),
                schedule.getDestinationAccountId(), schedule.getCategoryId(), amountMinor,
                schedule.getCurrencyCode(), dueDate.atStartOfDay(ZoneOffset.UTC).toInstant(), dueDate,
                "UTC", schedule.getTitle(), null, "recurring", schedule.getId(),
                TransactionStatus.COMPLETED, "Generated from recurring schedule"));
        if (previous != null) {
            entityManager.createNativeQuery("""
                    update payment_records set transaction_id = :transactionId, title = :title,
                      source_account_id = :sourceAccountId, destination_account_id = :destinationAccountId,
                      category_id = :categoryId, type = :type, amount_minor = :amount,
                      currency_code = :currency, status = 'completed', execution_date = :executionDate,
                      failure_reason = null, updated_at = current_timestamp, notes = :notes
                    where id = :paymentId and owner_id = :ownerId
                    """)
                    .setParameter("transactionId", transaction.id())
                    .setParameter("title", schedule.getTitle())
                    .setParameter("sourceAccountId", schedule.getSourceAccountId())
                    .setParameter("destinationAccountId", schedule.getDestinationAccountId())
                    .setParameter("categoryId", schedule.getCategoryId())
                    .setParameter("type", schedule.getType().value())
                    .setParameter("amount", amountMinor)
                    .setParameter("currency", schedule.getCurrencyCode())
                    .setParameter("executionDate", executionTime)
                    .setParameter("notes", "Generated from recurring schedule")
                    .setParameter("paymentId", previous.id())
                    .setParameter("ownerId", ownerId)
                    .executeUpdate();
            return;
        }
        entityManager.createNativeQuery("""
                insert into payment_records (id, owner_id, recurring_transaction_id, transaction_id, title,
                  source_account_id, destination_account_id, category_id, type, amount_minor, currency_code,
                  due_date, status, execution_date, notes)
                values (:id, :ownerId, :scheduleId, :transactionId, :title, :sourceAccountId,
                  :destinationAccountId, :categoryId, :type, :amount, :currency, :dueDate,
                  'completed', :executionDate, :notes)
                """)
                .setParameter("id", UUID.randomUUID().toString())
                .setParameter("ownerId", ownerId)
                .setParameter("scheduleId", schedule.getId())
                .setParameter("transactionId", transaction.id())
                .setParameter("title", schedule.getTitle())
                .setParameter("sourceAccountId", schedule.getSourceAccountId())
                .setParameter("destinationAccountId", schedule.getDestinationAccountId())
                .setParameter("categoryId", schedule.getCategoryId())
                .setParameter("type", schedule.getType().value())
                .setParameter("amount", amountMinor)
                .setParameter("currency", schedule.getCurrencyCode())
                .setParameter("dueDate", dueDate)
                .setParameter("executionDate", executionTime)
                .setParameter("notes", "Generated from recurring schedule")
                .executeUpdate();
    }

    private PaymentRecordState paymentRecord(String ownerId, String scheduleId, LocalDate dueDate) {
        List<?> rows = entityManager.createNativeQuery("""
                select id, status, transaction_id from payment_records where owner_id = :ownerId
                  and recurring_transaction_id = :scheduleId and due_date = :dueDate
                order by created_at desc limit 1 for update
                """)
                .setParameter("ownerId", ownerId)
                .setParameter("scheduleId", scheduleId)
                .setParameter("dueDate", dueDate)
                .getResultList();
        if (rows.isEmpty()) return null;
        Object[] row = (Object[]) rows.getFirst();
        return new PaymentRecordState((String) row[0], "completed".equals(row[1]) && row[2] != null);
    }

    private void validateReferences(String ownerId, String sourceId, String destinationId,
                                    String categoryId, String currency) {
        validateAccount(ownerId, sourceId, currency);
        if (destinationId != null && !destinationId.isBlank()) validateAccount(ownerId, destinationId, currency);
        if (categoryId != null && !categoryId.isBlank()
                && categoryRepository.findByIdAndOwnerIdAndDeletedAtIsNull(categoryId.trim(), ownerId).isEmpty()) {
            throw new ResourceNotFoundException("Category not found for this user");
        }
    }

    private void validateAccount(String ownerId, String accountId, String currency) {
        AccountEntity account = accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull(accountId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found for this user"));
        if (!"active".equals(account.getStatus().value())) {
            throw new ConflictException("Recurring schedules can only use active accounts");
        }
        if (!currency.equals(account.getCurrencyCode())) {
            throw new IllegalArgumentException("Schedule currency must match each account currency");
        }
    }

    private static void validate(String title, String sourceId, String destinationId, String categoryId,
            RecurringType type, Long amount, String currency, Frequency frequency, Integer intervalCount,
            String intervalUnit, LocalDate start, LocalDate end, LocalDate next) {
        if (title == null || title.isBlank() || title.trim().length() > 200) {
            throw new IllegalArgumentException("Title must contain 1 to 200 characters");
        }
        if (amount == null || amount <= 0) throw new IllegalArgumentException("Amount must be greater than zero");
        if (currency == null || !currency.matches("[A-Z]{3}") || !isCurrencyCode(currency)) {
            throw new IllegalArgumentException("Currency code must be a valid uppercase ISO 4217 code");
        }
        boolean transfer = type == RecurringType.TRANSFER;
        boolean hasDestination = destinationId != null && !destinationId.isBlank();
        if (transfer != hasDestination) {
            throw new IllegalArgumentException("Transfers require a destination; other types must not have one");
        }
        if (transfer && sourceId.equals(destinationId)) {
            throw new IllegalArgumentException("Transfer source and destination must differ");
        }
        if (start.isAfter(next) || (end != null && (end.isBefore(start) || next.isAfter(end)))) {
            throw new IllegalArgumentException("Schedule dates must be ordered start <= next <= end");
        }
        if (intervalCount == null || intervalCount < 1) {
            throw new IllegalArgumentException("intervalCount must be at least 1");
        }
        if (!List.of("days", "weeks", "months", "years").contains(intervalUnit)) {
            throw new IllegalArgumentException("intervalUnit must be days, weeks, months, or years");
        }
        if (frequency != Frequency.CUSTOM && intervalCount != 1) {
            throw new IllegalArgumentException("intervalCount is configurable only for custom frequency");
        }
    }

    private static boolean isCurrencyCode(String code) {
        try { return Currency.getInstance(code) != null; }
        catch (IllegalArgumentException ex) { return false; }
    }

    public static LocalDate nextDate(RecurringTransactionEntity schedule, LocalDate from) {
        return switch (schedule.getFrequency()) {
            case ONCE -> from;
            case DAILY -> from.plusDays(1);
            case WEEKLY -> from.plusWeeks(1);
            case MONTHLY -> from.plusMonths(1);
            case QUARTERLY -> from.plusMonths(3);
            case YEARLY -> from.plusYears(1);
            case CUSTOM -> switch (schedule.getIntervalUnit()) {
                case "days" -> from.plusDays(schedule.getIntervalCount());
                case "weeks" -> from.plusWeeks(schedule.getIntervalCount());
                case "years" -> from.plusYears(schedule.getIntervalCount());
                default -> from.plusMonths(schedule.getIntervalCount());
            };
        };
    }

    private static String normalizeUnit(String unit) {
        if (unit == null) return null;
        return switch (unit.trim().toLowerCase()) {
            case "day", "days" -> "days";
            case "week", "weeks" -> "weeks";
            case "month", "months" -> "months";
            case "year", "years" -> "years";
            default -> unit.trim().toLowerCase();
        };
    }

    private RecurringTransactionEntity find(String ownerId, String id) {
        return repository.findByIdAndOwnerIdAndDeletedAtIsNull(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Recurring transaction not found"));
    }
    private RecurringTransactionEntity findForUpdate(String ownerId, String id) {
        return repository.findForUpdate(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Recurring transaction not found"));
    }
    private static String normalize(String value) { return value == null || value.isBlank() ? null : value.trim(); }
    private static RecurringTransactionResponse response(RecurringTransactionEntity r) {
        return new RecurringTransactionResponse(r.getId(), r.getTitle(), r.getSourceAccountId(),
                r.getDestinationAccountId(), r.getCategoryId(), r.getType(), r.getAmountMinor(), r.getCurrencyCode(),
                r.getFrequency(), r.getIntervalCount(), r.getIntervalUnit(), r.getStartDate(), r.getEndDate(),
                r.getNextExecutionDate(), r.getLastExecutedAt(), r.isFlexibleAmount(), r.isActive(),
                r.getCreatedAt(), r.getUpdatedAt());
    }
    private static RecurringExecutionResponse execution(RecurringTransactionEntity r, int count,
                                                        boolean moreDue, boolean amountRequired) {
        return new RecurringExecutionResponse(response(r), count, moreDue, amountRequired);
    }
    private record PaymentRecordState(String id, boolean completed) { }
}
