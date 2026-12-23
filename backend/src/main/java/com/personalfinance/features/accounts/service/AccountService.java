package com.personalfinance.features.accounts.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.dto.AccountResponse;
import com.personalfinance.features.accounts.dto.CreateAccountRequest;
import com.personalfinance.features.accounts.dto.UpdateAccountRequest;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.entity.AccountStatus;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.common.idempotency.RestCreateIdempotencyService;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.Currency;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

@Service
public class AccountService {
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
        validateCurrencyCode(request.currencyCode());
        long openingBalanceMinor = request.openingBalanceMinor() == null
                ? 0
                : request.openingBalanceMinor();
        AccountEntity account = new AccountEntity(
                accountId,
                ownerId,
                request.name().trim(),
                request.type().trim(),
                trimToNull(request.institution()),
                trimToNull(request.maskedReference()),
                openingBalanceMinor,
                openingBalanceMinor,
                request.currencyCode(),
                request.status() == null ? AccountStatus.ACTIVE : request.status(),
                request.creditLimitMinor() == null ? 0 : request.creditLimitMinor(),
                request.interestRate() == null ? BigDecimal.ZERO : request.interestRate(),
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
    public AccountResponse get(String ownerId, String accountId) {
        return toResponse(findAccount(ownerId, accountId));
    }

    @Transactional
    public AccountResponse update(String ownerId, String accountId, UpdateAccountRequest request) {
        AccountEntity account = findAccount(ownerId, accountId);
        account.updateMetadata(
                request.name().trim(),
                request.type().trim(),
                trimToNull(request.institution()),
                trimToNull(request.maskedReference()),
                request.status(),
                request.creditLimitMinor(),
                request.interestRate(),
                request.openedAt(),
                request.notes());
        AccountEntity saved = accountRepository.save(account);
        auditLogService.record(ownerId, null, "account", saved.getId(), "update");
        AccountResponse response = toResponse(saved);
        changeCapture.upsert(ownerId, "account", saved.getId(), response);
        return response;
    }

    @Transactional
    public void delete(String ownerId, String accountId) {
        AccountEntity account = findAccount(ownerId, accountId);
        account.softDelete(Instant.now());
        accountRepository.save(account);
        auditLogService.record(ownerId, null, "account", account.getId(), "delete");
        changeCapture.tombstone(ownerId, "account", account.getId());
    }

    private AccountEntity findAccount(String ownerId, String accountId) {
        return accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull(accountId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found"));
    }

    private static void validateCurrencyCode(String currencyCode) {
        if (currencyCode == null || !ISO_CURRENCY_CODES.contains(currencyCode)) {
            throw new IllegalArgumentException("Currency code must be a valid ISO 4217 code");
        }
    }

    private static String trimToNull(String value) {
        if (value == null) {
            return null;
        }
        String trimmed = value.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }

    private static AccountResponse toResponse(AccountEntity account) {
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
