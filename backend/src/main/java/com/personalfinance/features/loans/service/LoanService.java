package com.personalfinance.features.loans.service;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.loans.dto.CreateLoanRequest;
import com.personalfinance.features.loans.dto.LoanResponse;
import com.personalfinance.features.loans.dto.LoanSummaryResponse;
import com.personalfinance.features.loans.dto.UpdateLoanRequest;
import com.personalfinance.features.loans.entity.LoanEntity;
import com.personalfinance.features.loans.entity.LoanStatus;
import com.personalfinance.features.loans.repository.LoanRepository;
import com.personalfinance.features.loans.repository.LoanRepaymentRepository;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import com.personalfinance.features.transactions.service.TransactionService;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.BigInteger;
import java.time.DateTimeException;
import java.time.Instant;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Currency;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

@Service
public class LoanService {
    private static final BigInteger ZERO = BigInteger.ZERO;
    private final LoanRepository loanRepository;
    private final AccountRepository accountRepository;
    private final AuditLogService auditLogService;
    private final LoanRepaymentRepository repaymentRepository;
    private final TransactionRepository transactionRepository;
    private final TransactionService transactionService;
    private final SyncChangeCaptureService changeCapture;

    public LoanService(LoanRepository loanRepository, AccountRepository accountRepository,
                       AuditLogService auditLogService, LoanRepaymentRepository repaymentRepository,
                       TransactionRepository transactionRepository, TransactionService transactionService,
                       SyncChangeCaptureService changeCapture) {
        this.loanRepository = loanRepository;
        this.accountRepository = accountRepository;
        this.auditLogService = auditLogService;
        this.repaymentRepository = repaymentRepository;
        this.transactionRepository = transactionRepository;
        this.transactionService = transactionService;
        this.changeCapture = changeCapture;
    }

    @Transactional
    public LoanResponse create(String ownerId, CreateLoanRequest request) {
        return create(ownerId, UUID.randomUUID().toString(), request);
    }

    @Transactional
    public LoanResponse create(String ownerId, String loanId, CreateLoanRequest request) {
        validateTerms(request.borrowerLenderName(), request.principalMinor(), request.interestRate(),
                request.termMonths(), request.emiAmountMinor(), request.startDate());
        AccountEntity account = requireOwnedAccount(ownerId, request.accountId());
        LoanStatus status = request.status() == null ? LoanStatus.ACTIVE : request.status();
        if (status == LoanStatus.CLOSED) {
            throw new IllegalArgumentException("A loan with outstanding principal cannot be created closed");
        }
        LoanEntity loan = new LoanEntity(loanId, ownerId, account.getId(),
                request.borrowerLenderName().trim(), request.loanType(), request.principalMinor(),
                account.getCurrencyCode(), request.interestRate() == null ? BigDecimal.ZERO : request.interestRate(),
                Boolean.TRUE.equals(request.flexibleInterest()), request.termMonths(),
                request.emiAmountMinor() == null ? 0 : request.emiAmountMinor(), request.startDate(), status);
        LoanEntity saved = loanRepository.save(loan);
        if (Boolean.TRUE.equals(request.disburseToAccount())) {
            TransactionType type = request.loanType() == com.personalfinance.features.loans.entity.LoanType.BORROWED
                    ? TransactionType.INCOME : TransactionType.EXPENSE;
            transactionService.create(ownerId, new CreateTransactionRequest(
                    type, account.getId(), null, null, request.principalMinor(), account.getCurrencyCode(),
                    request.startDate().atStartOfDay().toInstant(java.time.ZoneOffset.UTC), request.startDate(), "UTC",
                    request.loanType() == com.personalfinance.features.loans.entity.LoanType.BORROWED
                            ? "Loan Disbursement: " + request.borrowerLenderName().trim()
                            : "Money Lent: " + request.borrowerLenderName().trim(),
                    request.borrowerLenderName().trim(), "Bank Transfer", "loan-disbursement:" + saved.getId(),
                    TransactionStatus.COMPLETED, "Loan principal disbursement"));
        }
        auditLogService.record(ownerId, null, "loan", saved.getId(), "create");
        LoanResponse result = response(saved);
        changeCapture.upsert(ownerId, "loan", saved.getId(), result);
        return result;
    }

    @Transactional(readOnly = true)
    public List<LoanResponse> list(String ownerId) {
        List<LoanEntity> loans = loanRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDesc(ownerId);
        return loans.stream().map(LoanService::response).toList();
    }

    @Transactional(readOnly = true)
    public LoanResponse get(String ownerId, String id) { return response(find(ownerId, id)); }

    @Transactional
    public LoanResponse update(String ownerId, String id, UpdateLoanRequest request) {
        LoanEntity loan = loanRepository.findForUpdate(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Loan not found"));
        validateTerms(request.borrowerLenderName(), loan.getPrincipalMinor(), request.interestRate(),
                request.termMonths(), request.emiAmountMinor(), request.startDate());
        if (request.loanType() != loan.getLoanType()
                && (repaymentRepository.existsByOwnerIdAndLoanId(ownerId, id)
                || transactionRepository.existsByOwnerIdAndReferenceNumberAndDeletedAtIsNull(
                        ownerId, "loan-disbursement:" + id))) {
            throw new ConflictException("Loan type cannot change after financial transactions are recorded");
        }
        if (loan.getStatus() == LoanStatus.CLOSED && request.status() == LoanStatus.ACTIVE) {
            throw new ConflictException("A closed loan cannot be reopened");
        }
        if (request.status() == LoanStatus.CLOSED && loan.getOutstandingMinor() > 0) {
            throw new ConflictException("A loan cannot be closed while principal remains outstanding");
        }
        loan.updateMetadata(request.borrowerLenderName().trim(), request.loanType(), request.interestRate(),
                request.flexibleInterest(), request.termMonths(), request.emiAmountMinor(), request.startDate(),
                request.status());
        LoanEntity saved = loanRepository.save(loan);
        auditLogService.record(ownerId, null, "loan", id, "update");
        LoanResponse result = response(saved);
        changeCapture.upsert(ownerId, "loan", id, result);
        return result;
    }

    @Transactional
    public void delete(String ownerId, String id) {
        LoanEntity loan = loanRepository.findForUpdate(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Loan not found"));
        if (loanRepository.hasRepayments(ownerId, id)
                || transactionRepository.existsByOwnerIdAndReferenceNumberAndDeletedAtIsNull(
                        ownerId, "loan-disbursement:" + id)) {
            throw new ConflictException("Loan has financial history and cannot be deleted");
        }
        loan.softDelete(Instant.now());
        loanRepository.save(loan);
        auditLogService.record(ownerId, null, "loan", id, "delete");
        changeCapture.tombstone(ownerId, "loan", id);
    }

    @Transactional(readOnly = true)
    public LoanSummaryResponse summary(String ownerId, String id) {
        LoanEntity loan = find(ownerId, id);
        Map<String, RepaymentTotals> totals = repaymentTotals(ownerId, List.of(id));
        return summaryResponse(loan, totals.getOrDefault(id, RepaymentTotals.ZERO));
    }

    @Transactional(readOnly = true)
    public List<LoanSummaryResponse> summaries(String ownerId) {
        List<LoanEntity> loans = loanRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDesc(ownerId);
        if (loans.isEmpty()) return List.of();
        Map<String, RepaymentTotals> totals = repaymentTotals(ownerId,
                loans.stream().map(LoanEntity::getId).toList());
        return loans.stream().map(loan -> summaryResponse(loan,
                totals.getOrDefault(loan.getId(), RepaymentTotals.ZERO))).toList();
    }

    private Map<String, RepaymentTotals> repaymentTotals(String ownerId, List<String> loanIds) {
        if (loanIds.isEmpty()) return Map.of();
        Map<String, RepaymentTotals> result = new HashMap<>();
        for (Object[] row : loanRepository.repaymentTotals(ownerId, loanIds)) {
            String loanId = (String) row[0];
            result.put(loanId, new RepaymentTotals(toBigInteger(row[1]), toBigInteger(row[2]), toBigInteger(row[3])));
        }
        return result;
    }

    private LoanEntity find(String ownerId, String id) {
        return loanRepository.findByIdAndOwnerIdAndDeletedAtIsNull(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Loan not found"));
    }

    private AccountEntity requireOwnedAccount(String ownerId, String accountId) {
        return accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull(accountId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found for this user"));
    }

    private static void validateTerms(String name, Long principal, BigDecimal rate, Integer termMonths,
                                      Long emi, LocalDate startDate) {
        if (name == null || name.isBlank() || name.trim().length() > 200) {
            throw new IllegalArgumentException("Borrower or lender name must contain 1 to 200 characters");
        }
        if (principal == null || principal <= 0) throw new IllegalArgumentException("Principal must be greater than zero");
        if (rate != null && (rate.signum() < 0 || rate.precision() - rate.scale() > 3 || rate.scale() > 6)) {
            throw new IllegalArgumentException("Interest rate must fit NUMERIC(9,6) and not be negative");
        }
        if (termMonths == null || termMonths <= 0) throw new IllegalArgumentException("Term must be greater than zero");
        if (emi != null && emi < 0) throw new IllegalArgumentException("EMI amount cannot be negative");
        try {
            LocalDate maturity = startDate.plusMonths(termMonths);
            if (maturity.getYear() > 9999) {
                throw new IllegalArgumentException("Loan maturity date is outside supported date range");
            }
        } catch (DateTimeException ex) {
            throw new IllegalArgumentException("Loan maturity date is outside supported date range", ex);
        }
    }

    private static BigInteger toBigInteger(Object value) {
        if (value == null) return ZERO;
        if (value instanceof BigInteger bigInteger) return bigInteger;
        return new BigDecimal(value.toString()).toBigIntegerExact();
    }

    private static LoanResponse response(LoanEntity loan) {
        LocalDate maturityDate = loan.getStartDate().plusMonths(loan.getTermMonths());
        return new LoanResponse(loan.getId(), loan.getAccountId(), loan.getBorrowerLenderName(),
                loan.getLoanType(), loan.getPrincipalMinor(), loan.getOutstandingMinor(), loan.getCurrencyCode(),
                loan.getInterestRate(), loan.isFlexibleInterest(), loan.getTermMonths(), loan.getEmiAmountMinor(),
                loan.getStartDate(), maturityDate, loan.getStatus(), loan.getCreatedAt(), loan.getUpdatedAt());
    }

    private static LoanSummaryResponse summaryResponse(LoanEntity loan, RepaymentTotals totals) {
        return new LoanSummaryResponse(loan.getId(), loan.getLoanType(), loan.getStatus(), loan.getCurrencyCode(),
                loan.getPrincipalMinor(), loan.getOutstandingMinor(), totals.totalPaid(), totals.principalPaid(),
                totals.interestPaid());
    }

    private record RepaymentTotals(BigInteger totalPaid, BigInteger principalPaid, BigInteger interestPaid) {
        private static final RepaymentTotals ZERO = new RepaymentTotals(BigInteger.ZERO, BigInteger.ZERO, BigInteger.ZERO);
    }
}
