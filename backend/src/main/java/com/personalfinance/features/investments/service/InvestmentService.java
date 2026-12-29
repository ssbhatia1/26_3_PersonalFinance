package com.personalfinance.features.investments.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.investments.dto.CreateInvestmentRequest;
import com.personalfinance.features.investments.dto.InvestmentResponse;
import com.personalfinance.features.investments.dto.InvestmentSummaryResponse;
import com.personalfinance.features.investments.dto.UpdateInvestmentRequest;
import com.personalfinance.features.investments.entity.InvestmentEntity;
import com.personalfinance.features.investments.entity.InvestmentStatus;
import com.personalfinance.features.investments.entity.InvestmentType;
import com.personalfinance.features.investments.repository.InvestmentRepository;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.BigInteger;
import java.math.RoundingMode;
import java.time.Instant;
import java.util.Map;
import java.util.TreeMap;
import java.util.UUID;

@Service
public class InvestmentService {
    private static final BigDecimal ONE_HUNDRED = BigDecimal.valueOf(100);
    private static final int PERCENT_SCALE = 6;

    private final InvestmentRepository investmentRepository;
    private final AccountRepository accountRepository;
    private final AuditLogService auditLogService;
    private final SyncChangeCaptureService changeCapture;

    public InvestmentService(InvestmentRepository investmentRepository, AccountRepository accountRepository,
                             AuditLogService auditLogService, SyncChangeCaptureService changeCapture) {
        this.investmentRepository = investmentRepository;
        this.accountRepository = accountRepository;
        this.auditLogService = auditLogService;
        this.changeCapture = changeCapture;
    }

    @Transactional
    public InvestmentResponse create(String ownerId, CreateInvestmentRequest request) {
        return create(ownerId, UUID.randomUUID().toString(), request);
    }

    @Transactional
    public InvestmentResponse create(String ownerId, String investmentId, CreateInvestmentRequest request) {
        validate(request.name(), request.investedMinor(), request.currentValueMinor(), request.maturityAmountMinor(),
                request.currencyCode(), request.expectedReturnRate(), request.startDate(), request.maturityDate(),
                request.frequency());
        String accountId = normalize(request.accountId());
        validateAccount(ownerId, accountId);
        InvestmentEntity investment = new InvestmentEntity(investmentId, ownerId,
                request.name().trim(), request.type(), accountId, request.investedMinor(), request.currentValueMinor(),
                request.maturityAmountMinor(), request.currencyCode(), rateOrZero(request.expectedReturnRate()),
                request.startDate(), request.maturityDate(), normalize(request.frequency()), request.notes(),
                request.status() == null ? InvestmentStatus.ACTIVE : request.status());
        InvestmentEntity saved = investmentRepository.save(investment);
        auditLogService.record(ownerId, null, "investment", saved.getId(), "create");
        InvestmentResponse result = response(saved);
        changeCapture.upsert(ownerId, "investment", saved.getId(), result);
        return result;
    }

    @Transactional(readOnly = true)
    public java.util.List<InvestmentResponse> list(String ownerId, String typeFilter, String statusFilter) {
        InvestmentType type = parseType(typeFilter);
        InvestmentStatus status = parseStatus(statusFilter);
        return investmentRepository.findActiveByOwnerAndFilters(ownerId,
                type == null ? null : type.value(), status == null ? null : status.value())
                .stream().map(InvestmentService::response).toList();
    }

    @Transactional(readOnly = true)
    public InvestmentResponse get(String ownerId, String id) {
        return response(find(ownerId, id));
    }

    @Transactional
    public InvestmentResponse update(String ownerId, String id, UpdateInvestmentRequest request) {
        InvestmentEntity investment = investmentRepository.findForUpdate(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Investment not found"));
        validate(request.name(), request.investedMinor(), request.currentValueMinor(), request.maturityAmountMinor(),
                investment.getCurrencyCode(), request.expectedReturnRate(), request.startDate(),
                request.maturityDate(), request.frequency());
        String accountId = normalize(request.accountId());
        validateAccount(ownerId, accountId);
        investment.update(request.name().trim(), request.type(), accountId, request.investedMinor(),
                request.currentValueMinor(), request.maturityAmountMinor(), rateOrZero(request.expectedReturnRate()),
                request.startDate(), request.maturityDate(), normalize(request.frequency()), request.notes(),
                request.status());
        InvestmentEntity saved = investmentRepository.save(investment);
        auditLogService.record(ownerId, null, "investment", id, "update");
        InvestmentResponse result = response(saved);
        changeCapture.upsert(ownerId, "investment", id, result);
        return result;
    }

    @Transactional
    public void delete(String ownerId, String id) {
        InvestmentEntity investment = investmentRepository.findForUpdate(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Investment not found"));
        investment.softDelete(Instant.now());
        investmentRepository.save(investment);
        auditLogService.record(ownerId, null, "investment", id, "delete");
        changeCapture.tombstone(ownerId, "investment", id);
    }

    @Transactional(readOnly = true)
    public InvestmentSummaryResponse summary(String ownerId) {
        var investments = investmentRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDescCreatedAtDesc(ownerId);
        Map<String, PortfolioTotals> totalsByCurrency = new TreeMap<>();
        long activeCount = 0;
        for (InvestmentEntity investment : investments) {
            if (investment.getStatus() != InvestmentStatus.ACTIVE) continue;
            activeCount++;
            totalsByCurrency.computeIfAbsent(investment.getCurrencyCode(), ignored -> new PortfolioTotals())
                    .add(investment.getInvestedMinor(), investment.getCurrentValueMinor());
        }
        var currencySummaries = totalsByCurrency.entrySet().stream().map(entry -> {
            PortfolioTotals totals = entry.getValue();
            BigInteger gain = totals.currentValue.subtract(totals.invested);
            return new InvestmentSummaryResponse.CurrencyPortfolioSummary(entry.getKey(), totals.invested,
                    totals.currentValue, gain, percentage(gain, totals.invested));
        }).toList();
        return new InvestmentSummaryResponse(investments.size(), activeCount, currencySummaries);
    }

    private InvestmentEntity find(String ownerId, String id) {
        return investmentRepository.findByIdAndOwnerIdAndDeletedAtIsNull(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Investment not found"));
    }

    private void validateAccount(String ownerId, String accountId) {
        if (accountId == null) return;
        accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull(accountId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found for this user"));
    }

    private static void validate(String name, Long invested, Long currentValue, Long maturityAmount,
                                  String currency, BigDecimal expectedRate, java.time.LocalDate startDate,
                                  java.time.LocalDate maturityDate, String frequency) {
        if (name == null || name.isBlank() || name.trim().length() > 160) {
            throw new IllegalArgumentException("Investment name must contain 1 to 160 characters");
        }
        if (invested == null || invested < 0) throw new IllegalArgumentException("Invested amount cannot be negative");
        if (currentValue == null || currentValue < 0) throw new IllegalArgumentException("Current value cannot be negative");
        if (maturityAmount != null && maturityAmount < 0) {
            throw new IllegalArgumentException("Maturity amount cannot be negative");
        }
        if (currency == null || !currency.matches("^[A-Z]{3}$")) {
            throw new IllegalArgumentException("Currency code must contain three uppercase letters");
        }
        BigDecimal rate = rateOrZero(expectedRate);
        if (rate.signum() < 0 || rate.scale() > 6 || rate.precision() - rate.scale() > 3) {
            throw new IllegalArgumentException("Expected return rate must fit NUMERIC(9,6) and cannot be negative");
        }
        if (startDate == null) throw new IllegalArgumentException("Start date is required");
        if (maturityDate != null && maturityDate.isBefore(startDate)) {
            throw new IllegalArgumentException("Maturity date cannot be before start date");
        }
        if (frequency != null && frequency.length() > 24) {
            throw new IllegalArgumentException("Frequency cannot exceed 24 characters");
        }
    }

    private static InvestmentType parseType(String value) {
        return value == null || value.isBlank() ? null : InvestmentType.fromValue(value);
    }

    private static InvestmentStatus parseStatus(String value) {
        return value == null || value.isBlank() ? null : InvestmentStatus.fromValue(value.toLowerCase());
    }

    private static BigDecimal rateOrZero(BigDecimal rate) { return rate == null ? BigDecimal.ZERO : rate; }
    private static String normalize(String value) { return value == null || value.isBlank() ? null : value.trim(); }

    private static InvestmentResponse response(InvestmentEntity investment) {
        long gain = investment.getCurrentValueMinor() - investment.getInvestedMinor();
        return new InvestmentResponse(investment.getId(), investment.getName(), investment.getType(),
                investment.getAccountId(), investment.getInvestedMinor(), investment.getCurrentValueMinor(),
                investment.getMaturityAmountMinor(), investment.getCurrencyCode(), investment.getExpectedReturnRate(),
                investment.getStartDate(), investment.getMaturityDate(), investment.getFrequency(),
                investment.getNotes(), investment.getStatus(), gain,
                percentage(BigInteger.valueOf(gain), BigInteger.valueOf(investment.getInvestedMinor())),
                investment.getCreatedAt(), investment.getUpdatedAt());
    }

    private static BigDecimal percentage(BigInteger gain, BigInteger invested) {
        if (invested.signum() == 0) return BigDecimal.ZERO.setScale(PERCENT_SCALE);
        return new BigDecimal(gain).multiply(ONE_HUNDRED)
                .divide(new BigDecimal(invested), PERCENT_SCALE, RoundingMode.HALF_UP);
    }

    private static final class PortfolioTotals {
        private BigInteger invested = BigInteger.ZERO;
        private BigInteger currentValue = BigInteger.ZERO;
        void add(long investedMinor, long currentValueMinor) {
            invested = invested.add(BigInteger.valueOf(investedMinor));
            currentValue = currentValue.add(BigInteger.valueOf(currentValueMinor));
        }
    }
}
