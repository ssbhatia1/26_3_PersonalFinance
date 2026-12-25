package com.personalfinance.features.accounts;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.common.idempotency.RestCreateIdempotencyService;
import com.personalfinance.features.accounts.dto.CreateAccountRequest;
import com.personalfinance.features.accounts.dto.PatchAccountRequest;
import com.personalfinance.features.accounts.dto.UpdateAccountRequest;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.entity.AccountStatus;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.accounts.service.AccountService;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class AccountServiceTest {
    @Mock
    private AccountRepository accountRepository;
    @Mock
    private AuditLogService auditLogService;
    @Mock
    private SyncChangeCaptureService changeCapture;
    @Mock
    private RestCreateIdempotencyService idempotency;
    @InjectMocks
    private AccountService accountService;

    @Test
    void createInitializesCurrentBalanceFromExactOpeningMinorUnits() {
        when(accountRepository.existsById(any())).thenReturn(false);
        when(accountRepository.save(any(AccountEntity.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));
        CreateAccountRequest request = new CreateAccountRequest(
                "Main account", "Bank Account", null, null, 9_007_199_254_740_993L,
                "USD", null, null, null, null, null);

        var response = accountService.create("owner-a", request);

        ArgumentCaptor<AccountEntity> captor = ArgumentCaptor.forClass(AccountEntity.class);
        verify(accountRepository).save(captor.capture());
        assertEquals(9_007_199_254_740_993L, captor.getValue().getOpeningBalanceMinor());
        assertEquals(9_007_199_254_740_993L, captor.getValue().getCurrentBalanceMinor());
        assertEquals("active", response.status().value());
        verify(auditLogService).record("owner-a", null, "account", response.id(), "create");
        verify(changeCapture).upsert(eq("owner-a"), eq("account"), eq(response.id()), any());
    }

    @Test
    void createCanonicalizesAccountTypeAliases() {
        when(accountRepository.existsById(any())).thenReturn(false);
        when(accountRepository.save(any(AccountEntity.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));

        var cash = accountService.create("owner-a", new CreateAccountRequest(
                "Petty", "cash", null, null, 500L, "INR", null, null, null, null, null));
        var wallet = accountService.create("owner-a", new CreateAccountRequest(
                "PhonePe", "Digital Wallet", null, null, 0L, "INR", null, null, null, null, null));
        var savings = accountService.create("owner-a", new CreateAccountRequest(
                "Vault", "savings_account", null, null, 0L, "INR", null, null, null, null, null));

        assertEquals("Cash", cash.type());
        assertEquals("UPI / Digital Wallet", wallet.type());
        assertEquals("Savings Account", savings.type());
    }

    @Test
    void rejectsUnsupportedAccountTypeBeforePersisting() {
        CreateAccountRequest request = new CreateAccountRequest(
                "Main account", "CryptoPonzi", null, null, 0L,
                "USD", null, null, null, null, null);

        assertThrows(IllegalArgumentException.class,
                () -> accountService.create("owner-a", request));
        verifyNoInteractions(accountRepository, auditLogService, changeCapture);
    }

    @Test
    void rejectsDuplicateAccountIdOverwrite() {
        when(accountRepository.existsById("account-1")).thenReturn(true);
        CreateAccountRequest request = new CreateAccountRequest(
                "Main account", "Bank Account", null, null, 0L,
                "USD", null, null, null, null, null);

        assertThrows(ConflictException.class,
                () -> accountService.createWithId("owner-a", "account-1", request));
        verify(accountRepository, never()).save(any());
    }

    @Test
    void updateChangesMetadataButPreservesCurrencyAndBalances() {
        AccountEntity account = sampleAccount();
        when(accountRepository.findForUpdate("account-1", "owner-a"))
                .thenReturn(Optional.of(account));
        when(accountRepository.save(any(AccountEntity.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));
        UpdateAccountRequest request = new UpdateAccountRequest(
                "Updated name", "Bank Account", null, null, AccountStatus.FROZEN,
                50_000L, new BigDecimal("0.125000"), LocalDate.of(2026, 12, 10), "Updated");

        var response = accountService.update("owner-a", "account-1", request);

        assertEquals("Updated name", response.name());
        assertEquals("USD", response.currencyCode());
        assertEquals(100_000, response.openingBalanceMinor());
        assertEquals(76_500, response.currentBalanceMinor());
        assertEquals(new BigDecimal("0.125000"), response.interestRate());
        verify(changeCapture).upsert(eq("owner-a"), eq("account"), eq("account-1"), any());
    }

    @Test
    void updateWithNullSyncFieldsPreservesExistingCreditLimitRateAndStatus() {
        AccountEntity account = sampleAccount();
        when(accountRepository.findForUpdate("account-1", "owner-a"))
                .thenReturn(Optional.of(account));
        when(accountRepository.save(any(AccountEntity.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));

        UpdateAccountRequest syncUpdate = new UpdateAccountRequest(
                "Synced name", "bank", null, null, null, null, null, null, "From mobile");

        var response = accountService.update("owner-a", "account-1", syncUpdate);

        assertEquals("Synced name", response.name());
        assertEquals("Bank Account", response.type());
        assertEquals(AccountStatus.ACTIVE, response.status());
        assertEquals(new BigDecimal("0.100000"), response.interestRate());
    }

    @Test
    void patchUpdatesOnlySuppliedFieldsAndPreservesExistingValues() {
        AccountEntity account = sampleAccount();
        when(accountRepository.findForUpdate("account-1", "owner-a"))
                .thenReturn(Optional.of(account));
        when(accountRepository.save(any(AccountEntity.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));

        PatchAccountRequest patch = new PatchAccountRequest(
                null, "Savings Account", "HDFC", null, null, null, null, null, "Renamed type");

        var response = accountService.patch("owner-a", "account-1", patch);

        assertEquals("Old name", response.name());
        assertEquals("Savings Account", response.type());
        assertEquals("HDFC", response.institution());
        assertEquals("USD", response.currencyCode());
        assertEquals(100_000, response.openingBalanceMinor());
        assertEquals(76_500, response.currentBalanceMinor());
    }

    @Test
    void deleteRejectsAccountWithActiveFinancialReferences() {
        AccountEntity account = sampleAccount();
        when(accountRepository.findForUpdate("account-1", "owner-a"))
                .thenReturn(Optional.of(account));
        when(accountRepository.hasActiveReferences("owner-a", "account-1")).thenReturn(true);

        assertThrows(ConflictException.class,
                () -> accountService.delete("owner-a", "account-1"));
        verify(accountRepository, never()).save(any());
        verifyNoInteractions(changeCapture);
    }

    @Test
    void deleteSoftDeletesUnreferencedAccountAndPublishesTombstone() {
        AccountEntity account = sampleAccount();
        when(accountRepository.findForUpdate("account-1", "owner-a"))
                .thenReturn(Optional.of(account));
        when(accountRepository.hasActiveReferences("owner-a", "account-1")).thenReturn(false);

        accountService.delete("owner-a", "account-1");

        assertNotNull(account.getDeletedAt());
        verify(accountRepository).save(account);
        verify(auditLogService).record("owner-a", null, "account", "account-1", "delete");
        verify(changeCapture).tombstone("owner-a", "account", "account-1");
    }

    @Test
    void rejectsUnknownCurrencyBeforePersisting() {
        CreateAccountRequest request = new CreateAccountRequest(
                "Main account", "Bank Account", null, null, 0L,
                "ZZZ", null, null, null, null, null);

        assertThrows(IllegalArgumentException.class,
                () -> accountService.create("owner-a", request));
        verifyNoInteractions(accountRepository, auditLogService);
    }

    @Test
    void returnsNotFoundForAccountOutsideOwnerScope() {
        when(accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull("account-1", "owner-b"))
                .thenReturn(Optional.empty());

        assertThrows(ResourceNotFoundException.class,
                () -> accountService.get("owner-b", "account-1"));
    }

    private static AccountEntity sampleAccount() {
        return new AccountEntity(
                "account-1", "owner-a", "Old name", "Bank Account", null, null,
                100_000, 76_500, "USD", AccountStatus.ACTIVE, 0,
                new BigDecimal("0.100000"), null, null);
    }
}
