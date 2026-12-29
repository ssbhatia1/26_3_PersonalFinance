package com.personalfinance.features.loans;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.loans.dto.CreateLoanRepaymentRequest;
import com.personalfinance.features.loans.dto.LoanRepaymentResponse;
import com.personalfinance.features.loans.dto.UpdateLoanRepaymentRequest;
import com.personalfinance.features.loans.entity.LoanEntity;
import com.personalfinance.features.loans.entity.LoanRepaymentEntity;
import com.personalfinance.features.loans.entity.LoanStatus;
import com.personalfinance.features.loans.entity.LoanType;
import com.personalfinance.features.loans.entity.RepaymentStatus;
import com.personalfinance.features.loans.repository.LoanRepaymentRepository;
import com.personalfinance.features.loans.repository.LoanRepaymentIdempotencyRepository;
import com.personalfinance.features.loans.repository.LoanRepository;
import com.personalfinance.features.loans.service.LoanRepaymentService;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.dto.TransactionResponse;
import com.personalfinance.features.transactions.dto.UpdateTransactionRequest;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import com.personalfinance.features.transactions.service.TransactionService;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.Spy;
import org.mockito.junit.jupiter.MockitoExtension;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class LoanRepaymentServiceTest {
    @Mock private LoanRepository loanRepository;
    @Mock private LoanRepaymentRepository repaymentRepository;
    @Mock private LoanRepaymentIdempotencyRepository idempotencyRepository;
    @Mock private TransactionRepository transactionRepository;
    @Mock private TransactionService transactionService;
    @Mock private AuditLogService auditLogService;
    @Mock private SyncChangeCaptureService changeCapture;
    @Spy private ObjectMapper objectMapper = new ObjectMapper().registerModule(new JavaTimeModule());
    @InjectMocks private LoanRepaymentService service;

    @BeforeEach
    void noPriorIdempotencyReceipt() {
        lenient().when(idempotencyRepository.find(org.mockito.ArgumentMatchers.anyString(),
                org.mockito.ArgumentMatchers.anyString(), org.mockito.ArgumentMatchers.anyString()))
                .thenReturn(Optional.empty());
    }

    @Test
    void recordsSplitAndReducesOnlyPrincipalWhileDelegatingPaymentDebit() {
        LoanEntity loan = loan(LoanType.BORROWED, 50_000);
        when(loanRepository.findForUpdate("loan", "owner")).thenReturn(Optional.of(loan));
        when(transactionService.create(org.mockito.ArgumentMatchers.eq("owner"), any(CreateTransactionRequest.class)))
                .thenReturn(transactionResponse("txn", TransactionType.EXPENSE, 15_000, TransactionStatus.COMPLETED));
        when(repaymentRepository.saveAndFlush(any(LoanRepaymentEntity.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));

        LoanRepaymentResponse result = service.create("owner", "loan", "key-1",
                new CreateLoanRepaymentRequest("account", 10_000, 5_000, LocalDate.of(2026, 3, 1), "March"));

        assertEquals(15_000, result.paymentMinor());
        assertEquals(10_000, result.principalMinor());
        assertEquals(5_000, result.interestMinor());
        assertEquals(40_000, loan.getOutstandingMinor());
        ArgumentCaptor<CreateTransactionRequest> captor = ArgumentCaptor.forClass(CreateTransactionRequest.class);
        verify(transactionService).create(org.mockito.ArgumentMatchers.eq("owner"), captor.capture());
        assertEquals(TransactionType.EXPENSE, captor.getValue().type());
        assertEquals(15_000, captor.getValue().amountMinor());
    }

    @Test
    void lentLoanRepaymentRecordsAsIncomeAndOverpaymentIsRejected() {
        LoanEntity loan = loan(LoanType.LENT, 10_000);
        when(loanRepository.findForUpdate("loan", "owner")).thenReturn(Optional.of(loan));
        when(transactionService.create(org.mockito.ArgumentMatchers.eq("owner"), any(CreateTransactionRequest.class)))
                .thenReturn(transactionResponse("txn", TransactionType.INCOME, 12_000, TransactionStatus.COMPLETED));
        when(repaymentRepository.saveAndFlush(any(LoanRepaymentEntity.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));

        service.create("owner", "loan", "key-2", new CreateLoanRepaymentRequest("account", 10_000, 2_000,
                LocalDate.of(2026, 3, 1), null));
        assertEquals(0, loan.getOutstandingMinor());
        ArgumentCaptor<CreateTransactionRequest> captor = ArgumentCaptor.forClass(CreateTransactionRequest.class);
        verify(transactionService).create(org.mockito.ArgumentMatchers.eq("owner"), captor.capture());
        assertEquals(TransactionType.INCOME, captor.getValue().type());

        LoanEntity exhaustedLoan = loan(LoanType.LENT, 10_000);
        when(loanRepository.findForUpdate("loan", "owner")).thenReturn(Optional.of(exhaustedLoan));
        assertThrows(ConflictException.class, () -> service.create("owner", "loan", "key-3",
                new CreateLoanRepaymentRequest("account", 10_001, 0, LocalDate.now(), null)));
        verify(transactionService, org.mockito.Mockito.times(1)).create(org.mockito.ArgumentMatchers.eq("owner"),
                any(CreateTransactionRequest.class));
    }

    @Test
    void updateReversesOldAccountEffectAndCancelPreservesRepaymentRow() {
        LoanEntity loan = loan(LoanType.BORROWED, 40_000);
        LoanRepaymentEntity repayment = new LoanRepaymentEntity("repayment", "owner", "loan", "account",
                "txn", 15_000, 10_000, 5_000, "USD", LocalDate.of(2026, 3, 1), null);
        TransactionEntity transaction = transaction("txn", 15_000, TransactionStatus.COMPLETED);
        when(loanRepository.findForUpdate("loan", "owner")).thenReturn(Optional.of(loan));
        when(repaymentRepository.findForUpdate("repayment", "owner", "loan")).thenReturn(Optional.of(repayment));
        when(transactionRepository.findForUpdate("txn", "owner")).thenReturn(Optional.of(transaction));
        when(transactionService.update(org.mockito.ArgumentMatchers.eq("owner"), org.mockito.ArgumentMatchers.eq("txn"),
                any(UpdateTransactionRequest.class))).thenReturn(transactionResponse("txn", TransactionType.EXPENSE,
                7_000, TransactionStatus.COMPLETED));
        when(repaymentRepository.saveAndFlush(repayment)).thenReturn(repayment);

        var edited = service.update("owner", "loan", "repayment",
                new UpdateLoanRepaymentRequest("account", 5_000, 2_000, LocalDate.of(2026, 4, 1), null));
        assertEquals(45_000, loan.getOutstandingMinor());
        assertEquals(7_000, edited.paymentMinor());
        verify(transactionService).update(org.mockito.ArgumentMatchers.eq("owner"), org.mockito.ArgumentMatchers.eq("txn"),
                any(UpdateTransactionRequest.class));

        when(transactionService.update(org.mockito.ArgumentMatchers.eq("owner"), org.mockito.ArgumentMatchers.eq("txn"),
                any(UpdateTransactionRequest.class))).thenReturn(transactionResponse("txn", TransactionType.EXPENSE,
                7_000, TransactionStatus.REVERSED));
        var reversed = service.cancel("owner", "loan", "repayment");
        assertEquals(50_000, loan.getOutstandingMinor());
        assertEquals(RepaymentStatus.REVERSED, reversed.status());
        ArgumentCaptor<UpdateTransactionRequest> captor = ArgumentCaptor.forClass(UpdateTransactionRequest.class);
        verify(transactionService, org.mockito.Mockito.times(2)).update(
                org.mockito.ArgumentMatchers.eq("owner"), org.mockito.ArgumentMatchers.eq("txn"), captor.capture());
        assertEquals(TransactionStatus.REVERSED, captor.getAllValues().get(1).status());
    }

    @Test
    void replaysSameIdempotencyKeyWithoutCreatingAnotherPayment() throws Exception {
        var request = new CreateLoanRepaymentRequest("account", 1_000, 100,
                LocalDate.of(2026, 3, 1), "same request");
        LoanRepaymentResponse cached = new LoanRepaymentResponse("prior", "loan", "account", "txn", 1_100,
                1_000, 100, "USD", request.paymentDate(), request.notes(), RepaymentStatus.COMPLETED, null);
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        digest.update("loan".getBytes(StandardCharsets.UTF_8));
        digest.update((byte) 0);
        digest.update(objectMapper.writeValueAsBytes(request));
        String cachedJson = objectMapper.writeValueAsString(cached);
        var receipt = new LoanRepaymentIdempotencyRepository.Receipt("loan_repayment_create", digest.digest(),
                cachedJson);
        when(idempotencyRepository.find("owner", "loan_repayment_create", "same-key"))
                .thenReturn(Optional.of(receipt));

        LoanRepaymentResponse result = service.create("owner", "loan", "same-key", request);

        assertEquals("prior", result.id());
        verify(transactionService, org.mockito.Mockito.never()).create(
                org.mockito.ArgumentMatchers.eq("owner"), any(CreateTransactionRequest.class));
    }

    private static LoanEntity loan(LoanType type, long outstanding) {
        LoanEntity loan = new LoanEntity("loan", "owner", "account", "Counterparty", type, 50_000,
                "USD", BigDecimal.ZERO, false, 12, 0, LocalDate.of(2026, 1, 1), LoanStatus.ACTIVE);
        loan.setOutstandingMinor(outstanding);
        return loan;
    }

    private static TransactionEntity transaction(String id, long amount, TransactionStatus status) {
        return new TransactionEntity(id, "owner", "account", null, null, TransactionType.EXPENSE, amount,
                "USD", LocalDate.of(2026, 3, 1).atStartOfDay().toInstant(java.time.ZoneOffset.UTC),
                LocalDate.of(2026, 3, 1), "UTC", "Loan repayment", "Counterparty", null, null, status, null);
    }

    private static TransactionResponse transactionResponse(String id, TransactionType type, long amount,
                                                            TransactionStatus status) {
        return new TransactionResponse(id, "account", null, null, type, amount, "USD",
                LocalDate.of(2026, 3, 1).atStartOfDay().toInstant(java.time.ZoneOffset.UTC),
                LocalDate.of(2026, 3, 1), "UTC", "Loan repayment", "Counterparty", null, null, status,
                null, false, null, null);
    }
}
