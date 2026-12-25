package com.personalfinance.features.accounts.service;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.common.idempotency.RestCreateIdempotencyService;
import com.personalfinance.features.accounts.dto.AccountPageResponse;
import com.personalfinance.features.accounts.dto.AccountResponse;
import com.personalfinance.features.accounts.dto.AccountTypeInfo;
import com.personalfinance.features.accounts.dto.CreateAccountRequest;
import com.personalfinance.features.accounts.dto.PatchAccountRequest;
import com.personalfinance.features.accounts.dto.UpdateAccountRequest;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.entity.AccountStatus;
import com.personalfinance.features.accounts.entity.AccountType;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.Arrays;
import java.util.Currency;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

@Service
public class AccountService {
    private static final int MAX_NAME_LENGTH = 160;
    private static final int MAX_INSTITUTION_LENGTH = 160;
    private static final int MAX_REFERENCE_LENGTH = 80;
    private static final Set<String> ISO_CURRENCY_CODES = Currency.getAvailableCurrencies().stream()
            .map(Currency::getCurrencyCode)
            .filter(code -> !"XXX".equals(code))
            .collect(Collectors.toUnmodifiableSet());

    private final AccountRepository accountRepository;
    private final AuditLogService auditLogService;
    private final SyncChangeCaptureService changeCapture;
    private final RestCreateIdempotencyService idempotency;

    public AccountService(AccountRepository accountRepository, AuditLogService auditLogService,
                          SyncChangeCaptureService changeCapture, RestCreateIdempotencyService idempotency) {
        this.accountRepository = accountRepository;
        this.auditLogService = auditLogService;
        this.changeCapture = changeCapture;
        this.idempotency = idempotency;
    }

    @Transactional
    public AccountResponse create(String ownerId, CreateAccountRequest request) {
        return createWithId(ownerId, UUID.randomUUID().toString(), request);
    }

    @Transactional
    public AccountResponse create(String ownerId, CreateAccountRequest request, String idempotencyKey) {
        return idempotency.execute(ownerId, "account_create", idempotencyKey, request, AccountResponse.class,
                () -> createWithId(ownerId, UUID.randomUUID().toString(), request));
    }

    @Transactional
    public AccountResponse createWithId(String ownerId, String accountId, CreateAccountRequest request) {
        if (request == null) {
            throw new IllegalArgumentException("Account payload is required");
        }
        String validatedName = validateRequiredName(request.name());
        String canonicalType = AccountType.canonicalize(request.type());
        String institution = trimToNullWithLimit(request.institution(), MAX_INSTITUTION_LENGTH, "Institution");
        String maskedReference = trimToNullWithLimit(request.maskedReference(), MAX_REFERENCE_LENGTH, "Masked reference");
        validateCurrencyCode(request.currencyCode());
        long creditLimitMinor = validateCreditLimit(request.creditLimitMinor() == null ? 0L : request.creditLimitMinor());
        BigDecimal interestRate = validateInterestRate(request.interestRate() == null ? BigDecimal.ZERO : request.interestRate());

        if (accountRepository.existsById(accountId)) {
            throw new ConflictException("Account already exists");
        }
        long openingBalanceMinor = request.openingBalanceMinor() == null ? 0L : request.openingBalanceMinor();
        AccountEntity account = new AccountEntity(
                accountId,
                ownerId,
                validatedName,
                canonicalType,
                institution,
                maskedReference,
                openingBalanceMinor,
                openingBalanceMinor,
                request.currencyCode(),
                request.status() == null ? AccountStatus.ACTIVE : request.status(),
                creditLimitMinor,
                interestRate,
                request.openedAt(),
                request.notes());
        AccountEntity saved = accountRepository.save(account);
        auditLogService.record(ownerId, null, "account", saved.getId(), "create");
        AccountResponse response = toResponse(saved);
        changeCapture.upsert(ownerId, "account", saved.getId(), response);
        return response;
    }

    @Transactional(readOnly = true)
    public List<AccountResponse> list(String ownerId) {
        return accountRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByCreatedAtDesc(ownerId)
                .stream()
                .map(AccountService::toResponse)
                .toList();
    }

    @Transactional(readOnly = true)
    public List<AccountResponse> list(String ownerId, String statusFilter, String typeFilter,
                                      String currencyFilter, String search) {
        if (statusFilter == null && typeFilter == null && currencyFilter == null && (search == null || search.isBlank())) {
            return list(ownerId);
        }
        String normalizedStatus = parseStatusFilter(statusFilter);
        String normalizedType = parseTypeFilter(typeFilter);
        String normalizedCurrency = parseCurrencyFilter(currencyFilter);
        String searchPattern = toSearchPattern(search);
        return accountRepository.findFiltered(ownerId, normalizedStatus, normalizedType, normalizedCurrency, searchPattern)
                .stream()
                .map(AccountService::toResponse)
                .toList();
    }

    @Transactional(readOnly = true)
    public AccountPageResponse listPaged(String ownerId, int page, int size,
                                         String statusFilter, String typeFilter,
                                         String currencyFilter, String search) {
        if (page < 0 || size < 1 || size > 100) {
            throw new IllegalArgumentException("Page must be non-negative and size must be between 1 and 100");
        }
        String normalizedStatus = parseStatusFilter(statusFilter);
        String normalizedType = parseTypeFilter(typeFilter);
        String normalizedCurrency = parseCurrencyFilter(currencyFilter);
        String searchPattern = toSearchPattern(search);
        Page<AccountEntity> result = accountRepository.findFilteredPage(
                ownerId,
                normalizedStatus,
                normalizedType,
                normalizedCurrency,
                searchPattern,
                PageRequest.of(page, size, Sort.by(Sort.Order.desc("createdAt"), Sort.Order.desc("id"))));
        List<AccountResponse> items = result.getContent().stream().map(AccountService::toResponse).toList();
        return new AccountPageResponse(
                items,
                result.getNumber(),
                result.getSize(),
                result.getTotalElements(),
                result.getTotalPages(),
                result.hasNext());
    }

    @Transactional(readOnly = true)
    public List<AccountTypeInfo> supportedTypes() {
        return Arrays.stream(AccountType.values())
                .map(t -> new AccountTypeInfo(t.code(), t.displayName(), t.category(), t.liability(), t.aliases()))
                .toList();
    }

    @Transactional(readOnly = true)
    public AccountResponse get(String ownerId, String accountId) {
        return toResponse(findAccount(ownerId, accountId));
    }

    @Transactional
    public AccountResponse update(String ownerId, String accountId, UpdateAccountRequest request) {
        if (request == null) {
            throw new IllegalArgumentException("Account update payload is required");
        }
        String validatedName = validateRequiredName(request.name());
        String canonicalType = AccountType.canonicalize(request.type());
        String institution = trimToNullWithLimit(request.institution(), MAX_INSTITUTION_LENGTH, "Institution");
        String maskedReference = trimToNullWithLimit(request.maskedReference(), MAX_REFERENCE_LENGTH, "Masked reference");

        AccountEntity account = findAccountForUpdate(ownerId, accountId);
        AccountStatus targetStatus = request.status() != null ? request.status() : account.getStatus();
        long creditLimitMinor = request.creditLimitMinor() != null
                ? validateCreditLimit(request.creditLimitMinor())
                : account.getCreditLimitMinor();
        BigDecimal interestRate = request.interestRate() != null
                ? validateInterestRate(request.interestRate())
                : account.getInterestRate();

        account.updateMetadata(
                validatedName,
                canonicalType,
                institution,
                maskedReference,
                targetStatus,
                creditLimitMinor,
                interestRate,
                request.openedAt(),
                request.notes());
        AccountEntity saved = accountRepository.save(account);
        auditLogService.record(ownerId, null, "account", saved.getId(), "update");
        AccountResponse response = toResponse(saved);
        changeCapture.upsert(ownerId, "account", saved.getId(), response);
        return response;
    }

    @Transactional
    public AccountResponse patch(String ownerId, String accountId, PatchAccountRequest request) {
        if (request == null) {
            throw new IllegalArgumentException("Account patch payload is required");
        }
        AccountEntity account = findAccountForUpdate(ownerId, accountId);

        String nextName = request.name() != null
                ? validateRequiredName(request.name())
                : account.getName();
        String nextType = request.type() != null
                ? AccountType.canonicalize(request.type())
                : account.getType();
        String nextInstitution = request.institution() != null
                ? trimToNullWithLimit(request.institution(), MAX_INSTITUTION_LENGTH, "Institution")
                : account.getInstitution();
        String nextMaskedRef = request.maskedReference() != null
                ? trimToNullWithLimit(request.maskedReference(), MAX_REFERENCE_LENGTH, "Masked reference")
                : account.getMaskedReference();
        AccountStatus nextStatus = request.status() != null
                ? request.status()
                : account.getStatus();
        long nextCreditLimit = request.creditLimitMinor() != null
                ? validateCreditLimit(request.creditLimitMinor())
                : account.getCreditLimitMinor();
        BigDecimal nextInterestRate = request.interestRate() != null
                ? validateInterestRate(request.interestRate())
                : account.getInterestRate();
        java.time.LocalDate nextOpenedAt = request.openedAt() != null
                ? request.openedAt()
                : account.getOpenedAt();
        String nextNotes = request.notes() != null
                ? request.notes()
                : account.getNotes();

        account.updateMetadata(
                nextName,
                nextType,
                nextInstitution,
                nextMaskedRef,
                nextStatus,
                nextCreditLimit,
                nextInterestRate,
                nextOpenedAt,
                nextNotes);
        AccountEntity saved = accountRepository.save(account);
        auditLogService.record(ownerId, null, "account", saved.getId(), "update");
        AccountResponse response = toResponse(saved);
        changeCapture.upsert(ownerId, "account", saved.getId(), response);
        return response;
    }

    @Transactional
    public AccountResponse updateStatus(String ownerId, String accountId, AccountStatus status) {
        if (status == null) {
            throw new IllegalArgumentException("Account status is required");
        }
        AccountEntity account = findAccountForUpdate(ownerId, accountId);
        account.updateMetadata(
                account.getName(),
                account.getType(),
                account.getInstitution(),
                account.getMaskedReference(),
                status,
                account.getCreditLimitMinor(),
                account.getInterestRate(),
                account.getOpenedAt(),
                account.getNotes());
        AccountEntity saved = accountRepository.save(account);
        auditLogService.record(ownerId, null, "account", saved.getId(), "status:" + status.value());
        AccountResponse response = toResponse(saved);
        changeCapture.upsert(ownerId, "account", saved.getId(), response);
        return response;
    }

    @Transactional
    public void delete(String ownerId, String accountId) {
        AccountEntity account = findAccountForUpdate(ownerId, accountId);
        if (accountRepository.hasActiveReferences(ownerId, account.getId())) {
            throw new ConflictException(
                    "Account is referenced by active financial records and cannot be deleted; "
                    + "update its status to 'closed' or 'frozen' instead");
        }
        account.softDelete(Instant.now());
        accountRepository.save(account);
        auditLogService.record(ownerId, null, "account", account.getId(), "delete");
        changeCapture.tombstone(ownerId, "account", account.getId());
    }

    private AccountEntity findAccount(String ownerId, String accountId) {
        return accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull(accountId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found"));
    }

    private AccountEntity findAccountForUpdate(String ownerId, String accountId) {
        return accountRepository.findForUpdate(accountId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found"));
    }

    private static String validateRequiredName(String name) {
        if (name == null || name.isBlank()) {
            throw new IllegalArgumentException("Account name is required");
        }
        String trimmed = name.trim();
        if (trimmed.length() > MAX_NAME_LENGTH) {
            throw new IllegalArgumentException("Account name must not exceed " + MAX_NAME_LENGTH + " characters");
        }
        return trimmed;
    }

    private static String trimToNullWithLimit(String value, int maxLength, String fieldName) {
        String trimmed = trimToNull(value);
        if (trimmed != null && trimmed.length() > maxLength) {
            throw new IllegalArgumentException(fieldName + " must not exceed " + maxLength + " characters");
        }
        return trimmed;
    }

    private static long validateCreditLimit(long creditLimitMinor) {
        if (creditLimitMinor < 0) {
            throw new IllegalArgumentException("Credit limit cannot be negative");
        }
        return creditLimitMinor;
    }

    private static BigDecimal validateInterestRate(BigDecimal rate) {
        if (rate.signum() < 0 || rate.precision() - rate.scale() > 3 || rate.scale() > 6) {
            throw new IllegalArgumentException("Interest rate must fit NUMERIC(9,6) and not be negative");
        }
        return rate;
    }

    private static void validateCurrencyCode(String currencyCode) {
        if (currencyCode == null || !currencyCode.matches("^[A-Z]{3}$")
                || !ISO_CURRENCY_CODES.contains(currencyCode)) {
            throw new IllegalArgumentException("Currency code must be a valid ISO 4217 code");
        }
    }

    private static String parseStatusFilter(String statusFilter) {
        if (statusFilter == null || statusFilter.isBlank()) {
            return null;
        }
        return AccountStatus.fromValue(statusFilter.trim().toLowerCase(Locale.ROOT)).value();
    }

    private static String parseTypeFilter(String typeFilter) {
        if (typeFilter == null || typeFilter.isBlank()) {
            return null;
        }
        return AccountType.canonicalize(typeFilter);
    }

    private static String parseCurrencyFilter(String currencyFilter) {
        if (currencyFilter == null || currencyFilter.isBlank()) {
            return null;
        }
        String normalized = currencyFilter.trim().toUpperCase(Locale.ROOT);
        validateCurrencyCode(normalized);
        return normalized;
    }

    private static String toSearchPattern(String search) {
        if (search == null || search.isBlank()) {
            return null;
        }
        return "%" + search.trim().toLowerCase(Locale.ROOT) + "%";
    }

    private static String trimToNull(String value) {
        if (value == null) {
            return null;
        }
        String trimmed = value.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }

    public static AccountResponse toResponse(AccountEntity account) {
        return new AccountResponse(
                account.getId(),
                account.getName(),
                account.getType(),
                account.getInstitution(),
                account.getMaskedReference(),
                account.getOpeningBalanceMinor(),
                account.getCurrentBalanceMinor(),
                account.getCurrencyCode(),
                account.getStatus(),
                account.getCreditLimitMinor(),
                account.getInterestRate(),
                account.getOpenedAt(),
                account.getNotes(),
                account.getCreatedAt(),
                account.getUpdatedAt());
    }
}
