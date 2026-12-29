package com.personalfinance.features.financialgoals.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.financialgoals.dto.CreateFinancialGoalRequest;
import com.personalfinance.features.financialgoals.dto.FinancialGoalResponse;
import com.personalfinance.features.financialgoals.dto.FinancialGoalSummaryResponse;
import com.personalfinance.features.financialgoals.dto.UpdateFinancialGoalRequest;
import com.personalfinance.features.financialgoals.entity.FinancialGoalEntity;
import com.personalfinance.features.financialgoals.entity.GoalStatus;
import com.personalfinance.features.financialgoals.repository.FinancialGoalRepository;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.BigInteger;
import java.math.RoundingMode;
import java.time.Instant;
import java.time.LocalDate;
import java.util.Map;
import java.util.TreeMap;
import java.util.UUID;

@Service
public class FinancialGoalService {
    private static final BigDecimal ONE_HUNDRED = BigDecimal.valueOf(100);
    private static final int PERCENT_SCALE = 2;
    private final FinancialGoalRepository goalRepository;
    private final AccountRepository accountRepository;
    private final AuditLogService auditLogService;
    private final SyncChangeCaptureService changeCapture;

    public FinancialGoalService(FinancialGoalRepository goalRepository, AccountRepository accountRepository,
                                AuditLogService auditLogService, SyncChangeCaptureService changeCapture) {
        this.goalRepository = goalRepository;
        this.accountRepository = accountRepository;
        this.auditLogService = auditLogService;
        this.changeCapture = changeCapture;
    }

    @Transactional
    public FinancialGoalResponse create(String ownerId, CreateFinancialGoalRequest request) {
        return create(ownerId, UUID.randomUUID().toString(), request);
    }

    @Transactional
    public FinancialGoalResponse create(String ownerId, String goalId, CreateFinancialGoalRequest request) {
        long current = request.currentMinor() == null ? 0 : request.currentMinor();
        validate(request.name(), request.targetMinor(), current, request.currencyCode(), request.targetDate());
        String linkedAccountId = normalize(request.linkedAccountId());
        validateLinkedAccount(ownerId, linkedAccountId, request.currencyCode());
        FinancialGoalEntity goal = new FinancialGoalEntity(goalId, ownerId,
                request.name().trim(), request.targetMinor(), current, request.currencyCode(), request.targetDate(),
                linkedAccountId, iconOrDefault(request.icon()));
        FinancialGoalEntity saved = goalRepository.save(goal);
        auditLogService.record(ownerId, null, "financial_goal", saved.getId(), "create");
        FinancialGoalResponse result = response(saved, LocalDate.now());
        changeCapture.upsert(ownerId, "financial_goal", saved.getId(), result);
        return result;
    }

    @Transactional(readOnly = true)
    public java.util.List<FinancialGoalResponse> list(String ownerId) {
        LocalDate today = LocalDate.now();
        return goalRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByTargetDateAscCreatedAtAsc(ownerId)
                .stream().map(goal -> response(goal, today)).toList();
    }

    @Transactional(readOnly = true)
    public FinancialGoalResponse get(String ownerId, String id) {
        return response(find(ownerId, id), LocalDate.now());
    }

    @Transactional
    public FinancialGoalResponse update(String ownerId, String id, UpdateFinancialGoalRequest request) {
        FinancialGoalEntity goal = goalRepository.findForUpdate(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Financial goal not found"));
        validate(request.name(), request.targetMinor(), request.currentMinor(), request.currencyCode(),
                request.targetDate());
        String linkedAccountId = normalize(request.linkedAccountId());
        validateLinkedAccount(ownerId, linkedAccountId, request.currencyCode());
        goal.update(request.name().trim(), request.targetMinor(), request.currentMinor(), request.currencyCode(),
                request.targetDate(), linkedAccountId, iconOrDefault(request.icon()));
        FinancialGoalEntity saved = goalRepository.save(goal);
        auditLogService.record(ownerId, null, "financial_goal", id, "update");
        FinancialGoalResponse result = response(saved, LocalDate.now());
        changeCapture.upsert(ownerId, "financial_goal", id, result);
        return result;
    }

    @Transactional
    public void delete(String ownerId, String id) {
        FinancialGoalEntity goal = goalRepository.findForUpdate(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Financial goal not found"));
        goal.softDelete(Instant.now());
        goalRepository.save(goal);
        auditLogService.record(ownerId, null, "financial_goal", id, "delete");
        changeCapture.tombstone(ownerId, "financial_goal", id);
    }

    @Transactional(readOnly = true)
    public FinancialGoalSummaryResponse summary(String ownerId) {
        var goals = goalRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByTargetDateAscCreatedAtAsc(ownerId);
        LocalDate today = LocalDate.now();
        long completed = 0, overdue = 0, active = 0;
        Map<String, CurrencyTotals> byCurrency = new TreeMap<>();
        for (FinancialGoalEntity goal : goals) {
            GoalStatus status = status(goal, today);
            switch (status) {
                case COMPLETED -> completed++;
                case OVERDUE -> overdue++;
                case ACTIVE -> active++;
            }
            byCurrency.computeIfAbsent(goal.getCurrencyCode(), ignored -> new CurrencyTotals())
                    .add(goal.getTargetMinor(), goal.getCurrentMinor());
        }
        var totals = byCurrency.entrySet().stream().map(entry -> {
            CurrencyTotals value = entry.getValue();
            return new FinancialGoalSummaryResponse.CurrencyGoalSummary(entry.getKey(), value.goalCount,
                    value.target, value.current, value.target.subtract(value.current).max(BigInteger.ZERO));
        }).toList();
        return new FinancialGoalSummaryResponse(goals.size(), active, completed, overdue, totals);
    }

    private FinancialGoalEntity find(String ownerId, String id) {
        return goalRepository.findByIdAndOwnerIdAndDeletedAtIsNull(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Financial goal not found"));
    }

    private void validateLinkedAccount(String ownerId, String accountId, String currencyCode) {
        if (accountId == null) return;
        AccountEntity account = accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull(accountId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Linked account not found for this user"));
        if (!currencyCode.equals(account.getCurrencyCode())) {
            throw new IllegalArgumentException("Goal currency must match the linked account currency");
        }
    }

    private static void validate(String name, Long target, Long current, String currency, LocalDate targetDate) {
        if (name == null || name.isBlank() || name.trim().length() > 160) {
            throw new IllegalArgumentException("Goal name must contain 1 to 160 characters");
        }
        if (target == null || target <= 0) throw new IllegalArgumentException("Goal target must be greater than zero");
        if (current == null || current < 0) throw new IllegalArgumentException("Saved amount cannot be negative");
        if (current > target) throw new IllegalArgumentException("Saved amount cannot exceed the goal target");
        if (currency == null || !currency.matches("^[A-Z]{3}$")) {
            throw new IllegalArgumentException("Currency code must contain three uppercase letters");
        }
        if (targetDate == null) throw new IllegalArgumentException("Target date is required");
    }

    private static GoalStatus status(FinancialGoalEntity goal, LocalDate today) {
        if (goal.isCompleted() || goal.getCurrentMinor() >= goal.getTargetMinor()) return GoalStatus.COMPLETED;
        return goal.getTargetDate().isBefore(today) ? GoalStatus.OVERDUE : GoalStatus.ACTIVE;
    }

    private static FinancialGoalResponse response(FinancialGoalEntity goal, LocalDate today) {
        long remaining = Math.max(0, goal.getTargetMinor() - goal.getCurrentMinor());
        BigDecimal percentage = new BigDecimal(BigInteger.valueOf(goal.getCurrentMinor()))
                .multiply(ONE_HUNDRED).divide(BigDecimal.valueOf(goal.getTargetMinor()),
                        PERCENT_SCALE, RoundingMode.HALF_UP).min(ONE_HUNDRED);
        return new FinancialGoalResponse(goal.getId(), goal.getName(), goal.getTargetMinor(), goal.getCurrentMinor(),
                remaining, percentage, goal.getCurrencyCode(), goal.getTargetDate(), goal.getLinkedAccountId(),
                goal.getIcon(), status(goal, today), goal.isCompleted(), goal.getCreatedAt(), goal.getUpdatedAt());
    }

    private static String iconOrDefault(String icon) {
        String normalized = normalize(icon);
        return normalized == null ? "savings" : normalized;
    }

    private static String normalize(String value) { return value == null || value.isBlank() ? null : value.trim(); }

    private static final class CurrencyTotals {
        private long goalCount;
        private BigInteger target = BigInteger.ZERO;
        private BigInteger current = BigInteger.ZERO;
        void add(long targetMinor, long currentMinor) {
            goalCount++;
            target = target.add(BigInteger.valueOf(targetMinor));
            current = current.add(BigInteger.valueOf(currentMinor));
        }
    }
}
