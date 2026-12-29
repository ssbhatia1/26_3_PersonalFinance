package com.personalfinance.features.loans.service;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.loans.dto.CreateLoanRepaymentRequest;
import com.personalfinance.features.loans.dto.LoanRepaymentResponse;
import com.personalfinance.features.loans.dto.LoanRepaymentSummaryResponse;
import com.personalfinance.features.loans.dto.UpdateLoanRepaymentRequest;
import com.personalfinance.features.loans.entity.LoanEntity;
import com.personalfinance.features.loans.entity.LoanRepaymentEntity;
import com.personalfinance.features.loans.entity.LoanType;
import com.personalfinance.features.loans.entity.RepaymentStatus;
import com.personalfinance.features.loans.repository.LoanRepaymentRepository;
import com.personalfinance.features.loans.repository.LoanRepaymentIdempotencyRepository;
import com.personalfinance.features.loans.repository.LoanRepository;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.dto.TransactionResponse;
import com.personalfinance.features.transactions.dto.UpdateTransactionRequest;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import com.personalfinance.features.transactions.service.TransactionService;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;

import java.math.BigInteger;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;

@Service
public class LoanRepaymentService {
    private final LoanRepository loanRepository;
    private final LoanRepaymentRepository repaymentRepository;
    private final LoanRepaymentIdempotencyRepository idempotencyRepository;
    private final TransactionRepository transactionRepository;
    private final TransactionService transactionService;
    private final AuditLogService auditLogService;
    private final ObjectMapper objectMapper;
    private final SyncChangeCaptureService changeCapture;

    public LoanRepaymentService(LoanRepository loanRepository, LoanRepaymentRepository repaymentRepository,
                                LoanRepaymentIdempotencyRepository idempotencyRepository,
                                TransactionRepository transactionRepository, TransactionService transactionService,
                                AuditLogService auditLogService, ObjectMapper objectMapper,
                                SyncChangeCaptureService changeCapture) {
        this.loanRepository = loanRepository;
        this.repaymentRepository = repaymentRepository;
        this.idempotencyRepository = idempotencyRepository;
        this.transactionRepository = transactionRepository;
        this.transactionService = transactionService;
        this.auditLogService = auditLogService;
        this.objectMapper = objectMapper;
        this.changeCapture = changeCapture;
    }

    @Transactional
    public LoanRepaymentResponse create(String ownerId, String loanId, String idempotencyKey,
                                        CreateLoanRepaymentRequest request) {
        validateIdempotencyKey(idempotencyKey);
        byte[] payloadHash = payloadHash(loanId, request);
        var prior = existingResponse(ownerId, idempotencyKey, payloadHash);
        if (prior != null) return prior;
        LoanEntity loan = lockLoan(ownerId, loanId);
        // A concurrent duplicate can pass the optimistic receipt lookup while the first
        // request is still running. Recheck after taking the per-loan write lock.
        prior = existingResponse(ownerId, idempotencyKey, payloadHash);
        if (prior != null) return prior;
        long payment = paymentTotal(request.principalMinor(), request.interestMinor());
        if (request.principalMinor() > loan.getOutstandingMinor()) {
            throw new ConflictException("Repayment principal exceeds the loan's outstanding principal");
        }
        long outstanding = Math.subtractExact(loan.getOutstandingMinor(), request.principalMinor());
        TransactionResponse transaction = transactionService.create(ownerId, new CreateTransactionRequest(
                transactionType(loan), request.accountId(), null, null, payment, loan.getCurrencyCode(),
                request.paymentDate().atStartOfDay().toInstant(ZoneOffset.UTC), request.paymentDate(), "UTC",
                "Loan repayment", loan.getBorrowerLenderName(), null, null, TransactionStatus.COMPLETED,
                request.notes()));
        // The transaction service owns account locking and balance deltas; repayment and principal changes join its transaction.
        loan.setOutstandingMinor(outstanding);
        LoanRepaymentEntity repayment = new LoanRepaymentEntity(UUID.randomUUID().toString(), ownerId, loanId,
                request.accountId(), transaction.id(), payment, request.principalMinor(), request.interestMinor(),
                loan.getCurrencyCode(), request.paymentDate(), request.notes());
        LoanRepaymentEntity saved = repaymentRepository.saveAndFlush(repayment);
        auditLogService.record(ownerId, null, "loan_repayment", saved.getId(), "create");
        LoanRepaymentResponse response = response(saved, RepaymentStatus.COMPLETED);
        try {
            idempotencyRepository.save(UUID.randomUUID().toString(), ownerId, idempotencyKey,
                    "loan_repayment_create", payloadHash, 201, objectMapper.writeValueAsString(response));
        } catch (JsonProcessingException ex) {
            throw new IllegalStateException("Could not store repayment idempotency response", ex);
        }
        changeCapture.upsert(ownerId, "loan_repayment", saved.getId(), response);
        return response;
    }

    private LoanRepaymentResponse existingResponse(String ownerId, String idempotencyKey, byte[] payloadHash) {
        var prior = idempotencyRepository.find(ownerId, "loan_repayment_create", idempotencyKey);
        if (prior.isEmpty()) return null;
        var receipt = prior.get();
        if (!"loan_repayment_create".equals(receipt.operation())
                || !MessageDigest.isEqual(payloadHash, receipt.payloadHash())) {
            throw new ConflictException("Idempotency key was already used with a different request");
        }
        try {
            return objectMapper.readValue(receipt.responseJson(), LoanRepaymentResponse.class);
        } catch (JsonProcessingException ex) {
            throw new IllegalStateException("Stored repayment idempotency response is invalid", ex);
        }
    }

    @Transactional(readOnly = true)
    public List<LoanRepaymentResponse> list(String ownerId, String loanId) {
        requireLoan(ownerId, loanId);
        List<LoanRepaymentEntity> repayments = repaymentRepository
                .findAllByOwnerIdAndLoanIdOrderByPaymentDateDescCreatedAtDesc(ownerId, loanId);
        Set<String> reversed = reversedIds(ownerId, repayments);
        return repayments.stream().map(r -> response(r,
                reversed.contains(r.getId()) ? RepaymentStatus.REVERSED : RepaymentStatus.COMPLETED)).toList();
    }

    @Transactional(readOnly = true)
    public LoanRepaymentResponse get(String ownerId, String loanId, String repaymentId) {
        requireLoan(ownerId, loanId);
        LoanRepaymentEntity repayment = find(ownerId, loanId, repaymentId);
        boolean reversed = repaymentRepository.findReversedIds(ownerId, List.of(repaymentId)).contains(repaymentId);
        return response(repayment, reversed ? RepaymentStatus.REVERSED : RepaymentStatus.COMPLETED);
    }

    @Transactional
    public LoanRepaymentResponse update(String ownerId, String loanId, String repaymentId,
                                       UpdateLoanRepaymentRequest request) {
        LoanEntity loan = lockLoan(ownerId, loanId);
        LoanRepaymentEntity repayment = repaymentRepository.findForUpdate(repaymentId, ownerId, loanId)
                .orElseThrow(() -> new ResourceNotFoundException("Loan repayment not found"));
        TransactionEntity transaction = requireMutableLinkedTransaction(ownerId, repayment);
        long payment = paymentTotal(request.principalMinor(), request.interestMinor());
        BigInteger available = BigInteger.valueOf(loan.getOutstandingMinor())
                .add(BigInteger.valueOf(repayment.getPrincipalMinor()));
        if (request.principalMinor() < 0 || request.interestMinor() < 0) {
            throw new IllegalArgumentException("Repayment components cannot be negative");
        }
        if (BigInteger.valueOf(request.principalMinor()).compareTo(available) > 0) {
            throw new ConflictException("Repayment principal exceeds the loan's outstanding principal");
        }
        BigInteger next = available.subtract(BigInteger.valueOf(request.principalMinor()));
        if (next.compareTo(BigInteger.valueOf(loan.getPrincipalMinor())) > 0) {
            throw new ConflictException("Updated repayment would exceed the original principal");
        }
        long nextOutstanding = next.longValueExact();
        TransactionResponse updatedTransaction = transactionService.update(ownerId, transaction.getId(),
                new UpdateTransactionRequest(transaction.getType(), request.accountId(), null, null, payment,
                        loan.getCurrencyCode(), request.paymentDate().atStartOfDay().toInstant(ZoneOffset.UTC),
                        request.paymentDate(), "UTC", "Loan repayment", loan.getBorrowerLenderName(), null, null,
                        TransactionStatus.COMPLETED, request.notes()));
        repayment.update(request.accountId(), payment, request.principalMinor(), request.interestMinor(),
                request.paymentDate(), request.notes());
        loan.setOutstandingMinor(nextOutstanding);
        repaymentRepository.saveAndFlush(repayment);
        auditLogService.record(ownerId, null, "loan_repayment", repaymentId, "update");
        LoanRepaymentResponse result = response(repayment, updatedTransaction.status() == TransactionStatus.REVERSED
                ? RepaymentStatus.REVERSED : RepaymentStatus.COMPLETED);
        changeCapture.upsert(ownerId, "loan_repayment", repaymentId, result);
        return result;
    }

    @Transactional
    public LoanRepaymentResponse cancel(String ownerId, String loanId, String repaymentId) {
        LoanEntity loan = lockLoan(ownerId, loanId);
        LoanRepaymentEntity repayment = repaymentRepository.findForUpdate(repaymentId, ownerId, loanId)
                .orElseThrow(() -> new ResourceNotFoundException("Loan repayment not found"));
        TransactionEntity transaction = requireMutableLinkedTransaction(ownerId, repayment);
        long nextOutstanding = Math.addExact(loan.getOutstandingMinor(), repayment.getPrincipalMinor());
        if (nextOutstanding > loan.getPrincipalMinor()) {
            throw new ConflictException("Reversing this repayment would exceed the original principal");
        }
        transactionService.update(ownerId, transaction.getId(), new UpdateTransactionRequest(
                transaction.getType(), transaction.getSourceAccountId(), null, transaction.getCategoryId(),
                transaction.getAmountMinor(), transaction.getCurrencyCode(), transaction.getOccurredAtUtc(),
                transaction.getLocalDate(), transaction.getTimezoneId(), transaction.getDescription(),
                transaction.getPayeePayer(), transaction.getPaymentMethod(), transaction.getReferenceNumber(),
                TransactionStatus.REVERSED, transaction.getNotes()));
        loan.setOutstandingMinor(nextOutstanding);
        auditLogService.record(ownerId, null, "loan_repayment", repaymentId, "reverse");
        LoanRepaymentResponse result = response(repayment, RepaymentStatus.REVERSED);
        changeCapture.upsert(ownerId, "loan_repayment", repaymentId, result);
        return result;
    }

    @Transactional(readOnly = true)
    public LoanRepaymentSummaryResponse summary(String ownerId, String loanId) {
        LoanEntity loan = requireLoan(ownerId, loanId);
        List<LoanRepaymentEntity> repayments = repaymentRepository
                .findAllByOwnerIdAndLoanIdOrderByPaymentDateDescCreatedAtDesc(ownerId, loanId);
        Set<String> reversed = reversedIds(ownerId, repayments);
        BigInteger paid = BigInteger.ZERO;
        BigInteger principal = BigInteger.ZERO;
        BigInteger interest = BigInteger.ZERO;
        long count = 0;
        for (LoanRepaymentEntity repayment : repayments) {
            if (reversed.contains(repayment.getId())) continue;
            paid = paid.add(BigInteger.valueOf(repayment.getPaymentMinor()));
            principal = principal.add(BigInteger.valueOf(repayment.getPrincipalMinor()));
            interest = interest.add(BigInteger.valueOf(repayment.getInterestMinor()));
            count++;
        }
        return new LoanRepaymentSummaryResponse(loanId, loan.getCurrencyCode(), loan.getPrincipalMinor(),
                loan.getOutstandingMinor(), paid, principal, interest, count);
    }

    private LoanEntity lockLoan(String ownerId, String loanId) {
        LoanEntity loan = loanRepository.findForUpdate(loanId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Loan not found"));
        if (loan.getStatus().value().equals("closed")) throw new ConflictException("Closed loans cannot be repaid");
        return loan;
    }

    private LoanEntity requireLoan(String ownerId, String loanId) {
        return loanRepository.findByIdAndOwnerIdAndDeletedAtIsNull(loanId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Loan not found"));
    }

    private LoanRepaymentEntity find(String ownerId, String loanId, String repaymentId) {
        return repaymentRepository.findByIdAndOwnerIdAndLoanId(repaymentId, ownerId, loanId)
                .orElseThrow(() -> new ResourceNotFoundException("Loan repayment not found"));
    }

    private TransactionEntity requireMutableLinkedTransaction(String ownerId, LoanRepaymentEntity repayment) {
        if (repayment.getTransactionId() == null) {
            throw new ConflictException("This legacy repayment has no linked transaction and cannot be modified safely");
        }
        TransactionEntity transaction = transactionRepository.findForUpdate(repayment.getTransactionId(), ownerId)
                .orElseThrow(() -> new ConflictException("Linked repayment transaction is unavailable"));
        if (transaction.getStatus() != TransactionStatus.COMPLETED) {
            throw new ConflictException("This repayment has already been reversed or is not completed");
        }
        return transaction;
    }

    private Set<String> reversedIds(String ownerId, List<LoanRepaymentEntity> repayments) {
        if (repayments.isEmpty()) return Set.of();
        return new HashSet<>(repaymentRepository.findReversedIds(ownerId,
                repayments.stream().map(LoanRepaymentEntity::getId).toList()));
    }

    private static long paymentTotal(long principal, long interest) {
        if (principal < 0 || interest < 0) throw new IllegalArgumentException("Repayment components cannot be negative");
        try {
            long payment = Math.addExact(principal, interest);
            if (payment <= 0) throw new IllegalArgumentException("Repayment amount must be greater than zero");
            return payment;
        } catch (ArithmeticException ex) {
            throw new IllegalArgumentException("Repayment amount exceeds supported range", ex);
        }
    }

    private static void validateIdempotencyKey(String key) {
        if (key == null || key.isBlank() || key.length() > 128) {
            throw new IllegalArgumentException("X-Idempotency-Key must contain 1 to 128 characters");
        }
    }

    private byte[] payloadHash(String loanId, CreateLoanRepaymentRequest request) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            digest.update(loanId.getBytes(java.nio.charset.StandardCharsets.UTF_8));
            digest.update((byte) 0);
            digest.update(objectMapper.writeValueAsBytes(request));
            return digest.digest();
        } catch (NoSuchAlgorithmException | JsonProcessingException ex) {
            throw new IllegalStateException("Could not create repayment idempotency hash", ex);
        }
    }

    private static TransactionType transactionType(LoanEntity loan) {
        return loan.getLoanType() == LoanType.BORROWED ? TransactionType.EXPENSE : TransactionType.INCOME;
    }

    private static LoanRepaymentResponse response(LoanRepaymentEntity r, RepaymentStatus status) {
        return new LoanRepaymentResponse(r.getId(), r.getLoanId(), r.getAccountId(), r.getTransactionId(),
                r.getPaymentMinor(), r.getPrincipalMinor(), r.getInterestMinor(), r.getCurrencyCode(),
                r.getPaymentDate(), r.getNotes(), status, r.getCreatedAt());
    }
}
