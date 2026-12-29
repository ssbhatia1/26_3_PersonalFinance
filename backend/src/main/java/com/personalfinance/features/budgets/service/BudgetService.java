package com.personalfinance.features.budgets.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.budgets.dto.BudgetResponse;
import com.personalfinance.features.budgets.dto.CreateBudgetRequest;
import com.personalfinance.features.budgets.dto.UpdateBudgetRequest;
import com.personalfinance.features.budgets.entity.BudgetEntity;
import com.personalfinance.features.budgets.entity.BudgetPeriodType;
import com.personalfinance.features.budgets.entity.BudgetScope;
import com.personalfinance.features.budgets.repository.BudgetRepository;
import com.personalfinance.features.budgets.repository.BudgetSpendRow;
import com.personalfinance.features.categories.entity.CategoryEntity;
import com.personalfinance.features.categories.entity.CategoryType;
import com.personalfinance.features.categories.repository.CategoryRepository;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.time.YearMonth;
import java.util.Currency;
import java.util.List;
import java.util.UUID;

@Service
public class BudgetService {
    private final BudgetRepository budgetRepository;
    private final CategoryRepository categoryRepository;
    private final AccountRepository accountRepository;
    private final AuditLogService auditLogService;
    private final SyncChangeCaptureService changeCapture;

    public BudgetService(BudgetRepository budgetRepository, CategoryRepository categoryRepository,
                         AccountRepository accountRepository, AuditLogService auditLogService,
                         SyncChangeCaptureService changeCapture) {
        this.budgetRepository = budgetRepository;
        this.categoryRepository = categoryRepository;
        this.accountRepository = accountRepository;
        this.auditLogService = auditLogService;
        this.changeCapture = changeCapture;
    }

    @Transactional
    public BudgetResponse create(String ownerId, CreateBudgetRequest request) {
        return create(ownerId, UUID.randomUUID().toString(), request);
    }

    @Transactional
    public BudgetResponse create(String ownerId, String budgetId, CreateBudgetRequest request) {
        validate(request.scope(), request.periodType(), request.categoryId(), request.accountId(),
                request.amountLimitMinor(), request.currencyCode(), request.startDate(), request.endDate());
        validateReferences(ownerId, request.scope(), request.categoryId(), request.accountId(), request.currencyCode());
        if (budgetRepository.findByIdAndOwnerIdAndDeletedAtIsNull(budgetId, ownerId).isPresent()) {
            throw new ConflictException("Budget already exists");
        }
        BudgetEntity entity = new BudgetEntity(budgetId, ownerId, normalizeName(request.name()),
                request.scope(), request.periodType(), normalize(request.categoryId()), normalize(request.accountId()),
                request.amountLimitMinor(), request.currencyCode(), request.startDate(), request.endDate(),
                Boolean.TRUE.equals(request.recurring()));
        BudgetEntity saved = budgetRepository.save(entity);
        auditLogService.record(ownerId, null, "budget", saved.getId(), "create");
        BudgetResponse created = response(findSummaryRow(ownerId, saved.getId()));
        changeCapture.upsert(ownerId, "budget", saved.getId(), created);
        return created;
    }

    @Transactional(readOnly = true)
    public List<BudgetResponse> list(String ownerId) {
        return budgetRepository.findAllWithSpendByOwner(ownerId).stream().map(BudgetService::response).toList();
    }

    @Transactional(readOnly = true)
    public BudgetResponse get(String ownerId, String id) { return response(findSummaryRow(ownerId, id)); }

    @Transactional(readOnly = true)
    public BudgetResponse summary(String ownerId, String id) { return response(findSummaryRow(ownerId, id)); }

    @Transactional
    public BudgetResponse update(String ownerId, String id, UpdateBudgetRequest request) {
        BudgetEntity budget = budgetRepository.findByIdAndOwnerIdAndDeletedAtIsNull(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Budget not found"));
        validate(request.scope(), request.periodType(), request.categoryId(), request.accountId(),
                request.amountLimitMinor(), request.currencyCode(), request.startDate(), request.endDate());
        validateReferences(ownerId, request.scope(), request.categoryId(), request.accountId(), request.currencyCode());
        budget.update(normalizeName(request.name()), request.scope(), request.periodType(),
                normalize(request.categoryId()), normalize(request.accountId()), request.amountLimitMinor(),
                request.currencyCode(), request.startDate(), request.endDate(), request.recurring());
        budgetRepository.save(budget);
        auditLogService.record(ownerId, null, "budget", id, "update");
        BudgetResponse updated = response(findSummaryRow(ownerId, id));
        changeCapture.upsert(ownerId, "budget", id, updated);
        return updated;
    }

    @Transactional
    public void delete(String ownerId, String id) {
        BudgetEntity budget = budgetRepository.findByIdAndOwnerIdAndDeletedAtIsNull(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Budget not found"));
        budget.softDelete(Instant.now());
        budgetRepository.save(budget);
        auditLogService.record(ownerId, null, "budget", id, "delete");
        changeCapture.tombstone(ownerId, "budget", id);
    }

    private BudgetSpendRow findSummaryRow(String ownerId, String id) {
        return budgetRepository.findSummary(ownerId, id)
                .orElseThrow(() -> new ResourceNotFoundException("Budget not found"));
    }

    private void validateReferences(String ownerId, BudgetScope scope, String categoryId,
                                    String accountId, String currencyCode) {
        if (scope == BudgetScope.CATEGORY) {
            CategoryEntity category = categoryRepository.findByIdAndOwnerIdAndDeletedAtIsNull(categoryId.trim(), ownerId)
                    .orElseThrow(() -> new ResourceNotFoundException("Category not found for this user"));
            if (category.getType() != CategoryType.EXPENSE) {
                throw new IllegalArgumentException("Category budgets require an expense category");
            }
        }
        if (scope == BudgetScope.ACCOUNT) {
            AccountEntity account = accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull(accountId.trim(), ownerId)
                    .orElseThrow(() -> new ResourceNotFoundException("Account not found for this user"));
            if (!currencyCode.equals(account.getCurrencyCode())) {
                throw new IllegalArgumentException("Budget currency must match account currency");
            }
        }
    }

    private static void validate(BudgetScope scope, BudgetPeriodType periodType, String categoryId,
            String accountId, Long amount, String currency, java.time.LocalDate start,
            java.time.LocalDate end) {
        if (amount == null || amount <= 0) throw new IllegalArgumentException("Budget limit must be greater than zero");
        if (currency == null || !currency.matches("[A-Z]{3}") || !isCurrencyCode(currency)) {
            throw new IllegalArgumentException("Currency code must be a valid uppercase ISO 4217 code");
        }
        if (end.isBefore(start)) throw new IllegalArgumentException("Budget end date must not precede start date");
        boolean categoryScope = scope == BudgetScope.CATEGORY;
        boolean accountScope = scope == BudgetScope.ACCOUNT;
        if (categoryScope != (categoryId != null && !categoryId.isBlank())
                || accountScope != (accountId != null && !accountId.isBlank())
                || (categoryScope && accountId != null && !accountId.isBlank())
                || (accountScope && categoryId != null && !categoryId.isBlank())
                || (scope == BudgetScope.OVERALL && (categoryId != null && !categoryId.isBlank()
                        || accountId != null && !accountId.isBlank()))) {
            throw new IllegalArgumentException("Budget scope must have exactly its matching category or account reference");
        }
        if (periodType == BudgetPeriodType.MONTHLY) {
            YearMonth month = YearMonth.from(start);
            if (start.getDayOfMonth() != 1 || !end.equals(month.atEndOfMonth())) {
                throw new IllegalArgumentException("Monthly budgets must span a complete calendar month");
            }
        }
    }

    private static boolean isCurrencyCode(String code) {
        try { return Currency.getInstance(code) != null; }
        catch (IllegalArgumentException ex) { return false; }
    }
    private static String normalize(String value) { return value == null || value.isBlank() ? null : value.trim(); }
    private static String normalizeName(String value) { return normalize(value); }

    private static BudgetResponse response(BudgetSpendRow row) {
        BudgetEntity b = row.budget();
        long spent = row.spentMinor() == null ? 0 : row.spentMinor();
        BigDecimal utilization = BigDecimal.valueOf(spent).multiply(BigDecimal.valueOf(100))
                .divide(BigDecimal.valueOf(b.getAmountLimitMinor()), 2, RoundingMode.HALF_UP);
        return new BudgetResponse(b.getId(), b.getName(), b.getScope(), b.getPeriodType(), b.getCategoryId(),
                b.getAccountId(), b.getAmountLimitMinor(), b.getCurrencyCode(), b.getStartDate(), b.getEndDate(),
                b.isRecurring(), spent, Math.subtractExact(b.getAmountLimitMinor(), spent), utilization,
                b.getCreatedAt(), b.getUpdatedAt());
    }
}
