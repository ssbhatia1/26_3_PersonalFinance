package com.personalfinance.features.loans;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.loans.dto.CreateLoanRequest;
import com.personalfinance.features.loans.dto.UpdateLoanRequest;
import com.personalfinance.features.loans.entity.LoanEntity;
import com.personalfinance.features.loans.entity.LoanStatus;
import com.personalfinance.features.loans.entity.LoanType;
import com.personalfinance.features.loans.repository.LoanRepository;
import com.personalfinance.features.loans.repository.LoanRepaymentRepository;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import com.personalfinance.features.transactions.service.TransactionService;
import com.personalfinance.features.loans.service.LoanService;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class LoanServiceTest {
    @Mock private LoanRepository loanRepository;
    @Mock private AccountRepository accountRepository;
    @Mock private AuditLogService auditLogService;
    @Mock private LoanRepaymentRepository repaymentRepository;
    @Mock private TransactionRepository transactionRepository;
    @Mock private TransactionService transactionService;
    @Mock private SyncChangeCaptureService changeCapture;
    @InjectMocks private LoanService service;

    @Test
    void createsBorrowedLoanWithOriginalPrincipalAsOutstanding() {
        var account = new com.personalfinance.features.accounts.entity.AccountEntity("account", "owner", "Main",
                "Bank Account", null, null, 0, 0, "USD",
                com.personalfinance.features.accounts.entity.AccountStatus.ACTIVE, 0, BigDecimal.ZERO, null, null);
        when(accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull("account", "owner"))
                .thenReturn(Optional.of(account));
        when(loanRepository.save(any(LoanEntity.class))).thenAnswer(invocation -> invocation.getArgument(0));
        var request = new CreateLoanRequest("account", "Lender", LoanType.BORROWED,
                50_000L, new BigDecimal("8.500000"), false, 24, 2_500L,
                LocalDate.of(2026, 1, 31), null, false);

        var response = service.create("owner", request);

        assertEquals(50_000, response.principalMinor());
        assertEquals(50_000, response.outstandingMinor());
        assertEquals("USD", response.currencyCode());
        assertEquals(LocalDate.of(2028, 1, 31), response.maturityDate());
        verify(auditLogService).record("owner", null, "loan", response.id(), "create");
    }

    @Test
    void borrowedDisbursementCreatesIncomeThroughTransactionService() {
        var account = new com.personalfinance.features.accounts.entity.AccountEntity("account", "owner", "Main",
                "Bank Account", null, null, 0, 0, "USD",
                com.personalfinance.features.accounts.entity.AccountStatus.ACTIVE, 0, BigDecimal.ZERO, null, null);
        when(accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull("account", "owner"))
                .thenReturn(Optional.of(account));
        when(loanRepository.save(any(LoanEntity.class))).thenAnswer(invocation -> invocation.getArgument(0));
        service.create("owner", new CreateLoanRequest("account", "Lender", LoanType.BORROWED,
                50_000L, BigDecimal.ZERO, false, 12, 0L, LocalDate.of(2026, 1, 1), null, true));
        verify(transactionService).create(org.mockito.ArgumentMatchers.eq("owner"),
                org.mockito.ArgumentMatchers.argThat(request -> request.type()
                        == com.personalfinance.features.transactions.entity.TransactionType.INCOME
                        && request.amountMinor() == 50_000L
                        && request.referenceNumber().startsWith("loan-disbursement:")));
    }

    @Test
    void summaryUsesRecordedRepaymentsAndUpdateCannotSetBalances() {
        LoanEntity loan = loan();
        when(loanRepository.findByIdAndOwnerIdAndDeletedAtIsNull("loan", "owner"))
                .thenReturn(Optional.of(loan));
        when(loanRepository.repaymentTotals("owner", List.of("loan")))
                .thenReturn(List.<Object[]>of(new Object[]{"loan", 12_500L, 10_000L, 2_500L}));
        var summary = service.summary("owner", "loan");
        assertEquals(12_500, summary.totalRepaidMinor().longValueExact());
        assertEquals(10_000, summary.principalRepaidMinor().longValueExact());
        assertEquals(2_500, summary.interestPaidMinor().longValueExact());

        when(loanRepository.findForUpdate("loan", "owner")).thenReturn(Optional.of(loan));
        when(loanRepository.save(loan)).thenReturn(loan);
        service.update("owner", "loan", new UpdateLoanRequest("Updated lender", LoanType.LENT,
                new BigDecimal("7.000000"), false, 30, 3_000L,
                LocalDate.of(2026, 2, 1), LoanStatus.ACTIVE));
        assertEquals(100_000, loan.getPrincipalMinor());
        assertEquals(100_000, loan.getOutstandingMinor());
    }

    @Test
    void refusesDeletionWithRepaymentHistoryAndClosingWithOutstandingPrincipal() {
        LoanEntity loan = loan();
        when(loanRepository.findForUpdate("loan", "owner")).thenReturn(Optional.of(loan));
        when(loanRepository.hasRepayments("owner", "loan")).thenReturn(true);
        assertThrows(ConflictException.class, () -> service.delete("owner", "loan"));

        assertThrows(ConflictException.class, () -> service.update("owner", "loan",
                new UpdateLoanRequest("Lender", LoanType.BORROWED, BigDecimal.ZERO, false, 24, 0L,
                        LocalDate.of(2025, 1, 1), LoanStatus.CLOSED)));
    }

    private static LoanEntity loan() {
        return new LoanEntity("loan", "owner", "account", "Lender", LoanType.BORROWED,
                100_000, "USD", new BigDecimal("8.000000"), false, 24, 2_000,
                LocalDate.of(2025, 1, 1), LoanStatus.ACTIVE);
    }
}
