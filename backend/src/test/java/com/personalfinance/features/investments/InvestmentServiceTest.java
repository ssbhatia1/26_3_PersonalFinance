package com.personalfinance.features.investments;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.investments.dto.CreateInvestmentRequest;
import com.personalfinance.features.investments.dto.InvestmentResponse;
import com.personalfinance.features.investments.dto.UpdateInvestmentRequest;
import com.personalfinance.features.investments.entity.InvestmentEntity;
import com.personalfinance.features.investments.entity.InvestmentStatus;
import com.personalfinance.features.investments.entity.InvestmentType;
import com.personalfinance.features.investments.repository.InvestmentRepository;
import com.personalfinance.features.investments.service.InvestmentService;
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
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class InvestmentServiceTest {
    @Mock private InvestmentRepository investmentRepository;
    @Mock private AccountRepository accountRepository;
    @Mock private AuditLogService auditLogService;
    @Mock private SyncChangeCaptureService changeCapture;
    @InjectMocks private InvestmentService service;

    @Test
    void createsAndCalculatesManualGainAndReturnWithoutBalanceSideEffects() {
        when(investmentRepository.save(any(InvestmentEntity.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));
        InvestmentResponse response = service.create("owner", createRequest("Main fund", "USD", 10_000, 12_500));

        assertEquals(2_500, response.gainLossMinor());
        assertEquals(new BigDecimal("25.000000"), response.returnPercentage());
        assertEquals(InvestmentStatus.ACTIVE, response.status());
        assertEquals("mutual_fund", response.type().value());
        verify(accountRepository, never()).findByIdAndOwnerIdAndDeletedAtIsNull(any(), any());
        verify(auditLogService).record("owner", null, "investment", response.id(), "create");
    }

    @Test
    void zeroInvestmentHasZeroReturnAndLossUsesExactNegativeAmount() {
        when(investmentRepository.save(any(InvestmentEntity.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));
        var zero = service.create("owner", createRequest("Zero basis", "USD", 0, 100));
        var loss = service.create("owner", createRequest("Loss", "USD", 10_000, 7_500));

        assertEquals(BigDecimal.ZERO.setScale(6), zero.returnPercentage());
        assertEquals(100, zero.gainLossMinor());
        assertEquals(-2_500, loss.gainLossMinor());
        assertEquals(new BigDecimal("-25.000000"), loss.returnPercentage());
    }

    @Test
    void summaryGroupsAmountsByCurrencyAndExcludesClosedHoldingsFromTotals() {
        InvestmentEntity usd = entity("usd", "USD", InvestmentStatus.ACTIVE, 10_000, 12_000);
        InvestmentEntity inr = entity("inr", "INR", InvestmentStatus.ACTIVE, 20_000, 19_000);
        InvestmentEntity closed = entity("closed", "USD", InvestmentStatus.CLOSED, 30_000, 30_000);
        when(investmentRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDescCreatedAtDesc("owner"))
                .thenReturn(List.of(usd, inr, closed));

        var summary = service.summary("owner");

        assertEquals(3, summary.investmentCount());
        assertEquals(2, summary.activeCount());
        assertEquals(2, summary.byCurrency().size());
        assertEquals("INR", summary.byCurrency().get(0).currencyCode());
        assertEquals(new BigDecimal("20.000000"), summary.byCurrency().get(1).returnPercentage());
        assertEquals(new BigDecimal("-5.000000"), summary.byCurrency().get(0).returnPercentage());
    }

    @Test
    void rejectsNegativeValuesInvalidCurrencyAndInvalidDateRange() {
        var negativeValue = new CreateInvestmentRequest("Invalid", InvestmentType.STOCK, null, 10L, -1L,
                null, "USD", BigDecimal.ZERO, LocalDate.of(2026, 1, 1), null, null, null, null);
        assertThrows(IllegalArgumentException.class, () -> service.create("owner", negativeValue));
        var invalidCurrency = new CreateInvestmentRequest("Invalid", InvestmentType.STOCK, null, 10L, 10L,
                null, "usd", BigDecimal.ZERO, LocalDate.of(2026, 1, 1), null, null, null, null);
        assertThrows(IllegalArgumentException.class, () -> service.create("owner", invalidCurrency));
        var invalidDates = new CreateInvestmentRequest("Invalid", InvestmentType.STOCK, null, 10L, 10L,
                null, "USD", BigDecimal.ZERO, LocalDate.of(2026, 2, 1), LocalDate.of(2026, 1, 1), null, null, null);
        assertThrows(IllegalArgumentException.class, () -> service.create("owner", invalidDates));
        verify(investmentRepository, never()).save(any());
        assertEquals(InvestmentType.FIXED_DEPOSIT, InvestmentType.fromValue("fixed deposit"));
        assertEquals(InvestmentType.ETF, InvestmentType.fromValue("exchange_traded_fund"));
    }

    @Test
    void updatePreservesCurrencyAndDeleteIsSoftAndOwnerScoped() {
        InvestmentEntity investment = entity("investment", "USD", InvestmentStatus.ACTIVE, 10_000, 11_000);
        when(investmentRepository.findForUpdate("investment", "owner")).thenReturn(Optional.of(investment));
        when(investmentRepository.save(investment)).thenReturn(investment);
        var updated = service.update("owner", "investment", new UpdateInvestmentRequest("Updated", InvestmentType.ETF,
                null, 15_000L, 14_000L, null, BigDecimal.ONE, LocalDate.of(2025, 5, 1), null,
                "monthly", "manual valuation", InvestmentStatus.ACTIVE));
        assertEquals("USD", updated.currencyCode());
        assertEquals(-1_000, updated.gainLossMinor());

        service.delete("owner", "investment");
        assertEquals("investment", investment.getId());
        verify(investmentRepository, org.mockito.Mockito.times(2)).save(investment);
        org.junit.jupiter.api.Assertions.assertNotNull(investment.getDeletedAt());
        when(investmentRepository.findByIdAndOwnerIdAndDeletedAtIsNull("investment", "other"))
                .thenReturn(Optional.empty());
        assertThrows(ResourceNotFoundException.class, () -> service.get("other", "investment"));
    }

    private static CreateInvestmentRequest createRequest(String name, String currency, long invested, long current) {
        return new CreateInvestmentRequest(name, InvestmentType.MUTUAL_FUND, null, invested, current, null,
                currency, new BigDecimal("7.500000"), LocalDate.of(2025, 1, 1), null, null, "manual", null);
    }

    private static InvestmentEntity entity(String id, String currency, InvestmentStatus status,
                                           long invested, long current) {
        return new InvestmentEntity(id, "owner", id, InvestmentType.STOCK, null, invested, current,
                null, currency, BigDecimal.ZERO, LocalDate.of(2025, 1, 1), null, null, null, status);
    }
}
