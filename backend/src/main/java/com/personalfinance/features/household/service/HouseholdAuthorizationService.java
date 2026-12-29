package com.personalfinance.features.household.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.household.entity.HouseholdAccountShareEntity;
import com.personalfinance.features.household.repository.HouseholdAccountShareRepository;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

@Service
public class HouseholdAuthorizationService {
    public static final String VIEW = "view";
    public static final String TRANSACT = "transact";
    public static final String MANAGE = "manage";

    private final AccountRepository accountRepository;
    private final HouseholdAccountShareRepository shareRepository;

    public HouseholdAuthorizationService(
            AccountRepository accountRepository,
            HouseholdAccountShareRepository shareRepository) {
        this.accountRepository = accountRepository;
        this.shareRepository = shareRepository;
    }

    public AccountEntity requireAccountRead(String userId, String accountId) {
        AccountEntity account = accountRepository.findById(accountId)
                .filter(a -> a.getDeletedAt() == null)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found"));
        if (account.getOwnerId().equals(userId)) {
            return account;
        }
        if (hasActiveSharePermission(userId, accountId, Set.of(VIEW, TRANSACT, MANAGE))) {
            return account;
        }
        throw new ResourceNotFoundException("Account not found");
    }

    public void requireAccountOwnerMutation(String userId, String accountId) {
        AccountEntity account = accountRepository.findById(accountId)
                .filter(a -> a.getDeletedAt() == null)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found"));
        if (!account.getOwnerId().equals(userId)) {
            throw new AccessDeniedException("Only the account owner can manage account metadata");
        }
    }

    public AccountEntity requireTransactionAccountWrite(String userId, String accountId) {
        AccountEntity account = accountRepository.findById(accountId)
                .filter(a -> a.getDeletedAt() == null)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found"));
        if (account.getOwnerId().equals(userId)) {
            return account;
        }
        if (hasActiveSharePermission(userId, accountId, Set.of(TRANSACT, MANAGE))) {
            return account;
        }
        throw new AccessDeniedException("Transaction permission is required for this account");
    }

    public void requireTransactionRead(String userId, TransactionEntity transaction) {
        String sourceAccountId = transaction.getSourceAccountId();
        requireTransactionAccountRead(userId, sourceAccountId);
        if (transaction.getDestinationAccountId() != null) {
            requireTransactionAccountRead(userId, transaction.getDestinationAccountId());
        }
        if (!transaction.getOwnerId().equals(userId)
                && !isOwnedOrSharedAccount(userId, sourceAccountId)
                && !isOwnedOrSharedAccount(userId, transaction.getDestinationAccountId())) {
            throw new ResourceNotFoundException("Transaction not found");
        }
    }

    public void requireTransactionWrite(String userId, TransactionEntity transaction) {
        if (transaction.getOwnerId().equals(userId)) {
            requireAccountOwnerMutationIfOwned(userId, transaction.getSourceAccountId());
            if (transaction.getDestinationAccountId() != null) {
                requireAccountOwnerMutationIfOwned(userId, transaction.getDestinationAccountId());
            }
            return;
        }
        requireTransactionAccountWrite(userId, transaction.getSourceAccountId());
        if (transaction.getDestinationAccountId() != null) {
            requireTransactionAccountWrite(userId, transaction.getDestinationAccountId());
        }
    }

    public Map<String, AccountEntity> requireWriteAccounts(
            String userId,
            List<String> accountIds) {
        Map<String, AccountEntity> accounts = new LinkedHashMap<>();
        String ownerId = null;
        for (String accountId : new LinkedHashSet<>(accountIds)) {
            AccountEntity account = accountRepository.findById(accountId)
                    .filter(a -> a.getDeletedAt() == null)
                    .orElseThrow(() -> new ResourceNotFoundException("Account not found"));
            if (!account.getOwnerId().equals(userId)
                    && !hasActiveSharePermission(userId, accountId, Set.of(TRANSACT, MANAGE))) {
                throw new AccessDeniedException("Transaction permission is required for this account");
            }
            if (ownerId == null) {
                ownerId = account.getOwnerId();
            } else if (!ownerId.equals(account.getOwnerId())) {
                throw new AccessDeniedException(
                        "Transfers are only permitted between accounts owned by the same user");
            }
            accounts.put(accountId, account);
        }
        return accounts;
    }

    public String ownerIdForWriteAccounts(String userId, List<String> accountIds) {
        Map<String, AccountEntity> accounts = requireWriteAccounts(userId, accountIds);
        if (accounts.isEmpty()) {
            throw new ResourceNotFoundException("Account not found");
        }
        return accounts.values().iterator().next().getOwnerId();
    }

    public List<AccountEntity> findAccessibleAccounts(String userId) {
        LinkedHashMap<String, AccountEntity> accessible = new LinkedHashMap<>();
        for (AccountEntity account :
                accountRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByCreatedAtDesc(userId)) {
            accessible.put(account.getId(), account);
        }
        List<String> shareAccountIds = shareRepository.findActiveSharesForMember(userId).stream()
                .map(HouseholdAccountShareEntity::getAccountId)
                .toList();
        if (!shareAccountIds.isEmpty()) {
            for (AccountEntity account :
                    accountRepository.findAllByIdInAndDeletedAtIsNullOrderByCreatedAtDesc(shareAccountIds)) {
                accessible.put(account.getId(), account);
            }
        }
        return new ArrayList<>(accessible.values());
    }

    public List<String> findAccessibleAccountIds(String userId) {
        return findAccessibleAccounts(userId).stream().map(AccountEntity::getId).toList();
    }

    private void requireTransactionAccountRead(String userId, String accountId) {
        if (accountId == null) {
            return;
        }
        AccountEntity account = accountRepository.findById(accountId)
                .filter(a -> a.getDeletedAt() == null)
                .orElseThrow(() -> new ResourceNotFoundException("Transaction not found"));
        if (account.getOwnerId().equals(userId)
                || hasActiveSharePermission(userId, accountId, Set.of(VIEW, TRANSACT, MANAGE))) {
            return;
        }
        throw new ResourceNotFoundException("Transaction not found");
    }

    private boolean isOwnedOrSharedAccount(String userId, String accountId) {
        if (accountId == null) {
            return false;
        }
        return accountRepository.findById(accountId)
                .filter(a -> a.getDeletedAt() == null)
                .map(a -> a.getOwnerId().equals(userId)
                        || hasActiveSharePermission(userId, accountId, Set.of(VIEW, TRANSACT, MANAGE)))
                .orElse(false);
    }

    private void requireAccountOwnerMutationIfOwned(String userId, String accountId) {
        accountRepository.findById(accountId)
                .filter(a -> a.getDeletedAt() == null)
                .ifPresent(account -> {
                    if (!account.getOwnerId().equals(userId)) {
                        throw new AccessDeniedException("Only account owners can update account-owned transactions");
                    }
                });
    }

    private boolean hasActiveSharePermission(
            String userId,
            String accountId,
            Set<String> allowedPermissions) {
        return shareRepository.findActiveSharesForAccountAndMember(accountId, userId).stream()
                .map(HouseholdAccountShareEntity::getPermission)
                .anyMatch(allowedPermissions::contains);
    }
}
