package com.personalfinance.features.accounts;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.dto.CreateAccountRequest;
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
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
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
    @InjectMocks
    private AccountService accountService;

    @Test
    void createInitializesCurrentBalanceFromExactOpeningMinorUnits() {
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
    }

    @Test
    void updateChangesMetadataButPreservesCurrencyAndBalances() {
        AccountEntity account = new AccountEntity(
                "account-1", "owner-a", "Old name", "Bank Account", null, null,
                100_000, 76_500, "USD", AccountStatus.ACTIVE, 0,
                new BigDecimal("0.100000"), null, null);
        when(accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull("account-1", "owner-a"))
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
}
