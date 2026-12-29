package com.personalfinance.features.debtplanner;

import com.personalfinance.features.debtplanner.dto.DebtPlannerDtos.CurrencyDebtPlanResponse;
import com.personalfinance.features.debtplanner.service.DebtPlannerService;
import com.personalfinance.features.loans.entity.LoanEntity;
import com.personalfinance.features.loans.entity.LoanStatus;
import com.personalfinance.features.loans.entity.LoanType;
import com.personalfinance.features.loans.repository.LoanRepository;
import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class DebtPlannerServiceTest {
    private final LoanRepository loanRepository = mock(LoanRepository.class);
    private final DebtPlannerService service = new DebtPlannerService(loanRepository);

    @Test
    void returnsEmptyListWhenOwnerHasNoLoans() {
        when(loanRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDesc("u1"))
                .thenReturn(List.of());

        assertThat(service.buildPlans("u1", 0)).isEmpty();
    }

    @Test
    void rejectsNegativeExtraPayment() {
        assertThatThrownBy(() -> service.buildPlans("u1", -1))
                .isInstanceOf(IllegalArgumentException.class);
    }

    @Test
    void comparesAvalancheAndSnowballDeterministically() {
        LoanEntity low = new LoanEntity(
                "l1", "u1", "a1", "Small Low", LoanType.BORROWED,
                1000000L, "INR", new BigDecimal("5.00"), false, 12, 86000L,
                LocalDate.of(2025, 1, 1), LoanStatus.ACTIVE);
        LoanEntity high = new LoanEntity(
                "l2", "u1", "a1", "Large High", LoanType.BORROWED,
                5000000L, "INR", new BigDecimal("24.00"), false, 24, 264400L,
                LocalDate.of(2025, 1, 1), LoanStatus.ACTIVE);

        when(loanRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDesc("u1"))
                .thenReturn(List.of(low, high));
        when(loanRepository.repaymentTotals(eq("u1"), anyList())).thenReturn(List.of());

        List<CurrencyDebtPlanResponse> plans = service.buildPlans("u1", 150000L);
        assertThat(plans).hasSize(1);
        CurrencyDebtPlanResponse plan = plans.get(0);
        assertThat(plan.currencyCode()).isEqualTo("INR");
        assertThat(plan.avalanche().completedWithinHorizon()).isTrue();
        assertThat(plan.snowball().completedWithinHorizon()).isTrue();
        assertThat(plan.avalanche().totalInterestPaidMinor())
                .isLessThanOrEqualTo(plan.snowball().totalInterestPaidMinor());
        assertThat(plan.avalanche().totalInterestPaidMinor())
                .isLessThan(plan.baseline().totalInterestPaidMinor());
    }

    @Test
    void fixedRateSingleLoanConservesPrincipalInterestAndPayment() {
        LoanEntity loan = loan("fixed", "u1", "INR", 10_000L, 10_000L,
                "12.00", 5_100L, 12);
        givenLoans("u1", List.of(loan));

        var result = service.buildPlans("u1", 0).get(0).baseline();

        assertThat(result.completedWithinHorizon()).isTrue();
        assertThat(result.totalMonths()).isEqualTo(2);
        assertThat(result.totalPrincipalPaidMinor()).isEqualTo(10_000L);
        assertThat(result.totalInterestPaidMinor()).isEqualTo(150L);
        assertThat(result.totalPaidMinor()).isEqualTo(10_150L);
        assertThat(result.totalPaidMinor())
                .isEqualTo(result.totalPrincipalPaidMinor() + result.totalInterestPaidMinor());
        assertThat(result.loanResults().get(0).payoffMonth()).isEqualTo(2);
    }

    @Test
    void sharedParityFixtureUsesSnowballAndAvalancheOrderingAndConservesTotals() {
        LoanEntity smallZero = loan("small_zero", "u1", "INR", 1_000L, 1_000L,
                "0.00", 100L, 12);
        LoanEntity largeHigh = loan("large_high", "u1", "INR", 2_000L, 2_000L,
                "12.00", 100L, 24);
        givenLoans("u1", List.of(smallZero, largeHigh));

        var plan = service.buildPlans("u1", 3_000L).get(0);

        assertThat(plan.avalanche().payoffOrder()).containsExactly("large_high", "small_zero");
        assertThat(plan.snowball().payoffOrder()).containsExactly("small_zero", "large_high");
        for (var result : List.of(plan.avalanche(), plan.snowball())) {
            assertThat(result.totalMonths()).isEqualTo(1);
            assertThat(result.totalPrincipalPaidMinor()).isEqualTo(3_000L);
            assertThat(result.totalInterestPaidMinor()).isEqualTo(20L);
            assertThat(result.totalPaidMinor()).isEqualTo(3_020L);
            assertThat(result.totalPaidMinor())
                    .isEqualTo(result.totalPrincipalPaidMinor() + result.totalInterestPaidMinor());
        }
        assertThat(smallZero.getOutstandingMinor()).isEqualTo(1_000L);
        assertThat(largeHigh.getOutstandingMinor()).isEqualTo(2_000L);
        verify(loanRepository).findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDesc("u1");
        verify(loanRepository, never()).save(any(LoanEntity.class));
    }

    @Test
    void zeroInterestAndFinalPaymentBelowScheduledMinimumAreHandledExactly() {
        LoanEntity zero = loan("zero", "u1", "INR", 10_000L, 10_000L,
                "0.00", 3_333L, 12);
        LoanEntity smallFinal = loan("small_final", "u1", "INR", 10_000L, 2_500L,
                "0.00", 10_000L, 12);
        givenLoans("u1", List.of(zero, smallFinal));

        var result = service.buildPlans("u1", 0).get(0).baseline();

        assertThat(result.completedWithinHorizon()).isTrue();
        assertThat(result.totalInterestPaidMinor()).isZero();
        assertThat(result.totalPrincipalPaidMinor()).isEqualTo(12_500L);
        assertThat(result.totalPaidMinor()).isEqualTo(12_500L);
        assertThat(result.loanResults()).filteredOn(i -> i.loanId().equals("small_final"))
                .singleElement().satisfies(i -> assertThat(i.totalPaidMinor()).isEqualTo(2_500L));
    }

    @Test
    void derivesMissingEmiAsEstimateAndExcludesNonAmortizingPayment() {
        LoanEntity missingEmi = loan("derived", "u1", "INR", 1_000_000L, 100_000L,
                "0.00", 0L, 12);
        LoanEntity nonAmortizing = loan("non_amortizing", "u1", "INR", 10_000_000L, 10_000_000L,
                "24.00", 50_000L, 120);
        givenLoans("u1", List.of(missingEmi, nonAmortizing));

        var plan = service.buildPlans("u1", 0).get(0);

        var estimate = plan.loans().stream().filter(i -> i.loanId().equals("derived")).findFirst().orElseThrow();
        assertThat(estimate.minimumPaymentSource()).isEqualTo("derived_reducing_emi");
        assertThat(estimate.minimumMonthlyPaymentMinor()).isEqualTo(83_333L);
        assertThat(estimate.eligibleForOptimization()).isTrue();
        var excluded = plan.excludedFromOptimization().stream()
                .filter(i -> i.loanId().equals("non_amortizing")).findFirst().orElseThrow();
        assertThat(excluded.eligibleForOptimization()).isFalse();
        assertThat(excluded.exclusionReason()).contains("non-amortizing");
    }

    @Test
    void roundsHalfMinorUnitInterestHalfUp() {
        LoanEntity loan = loan("half_minor", "u1", "INR", 1L, 1L,
                "600.00", 2L, 1);
        givenLoans("u1", List.of(loan));

        var result = service.buildPlans("u1", 0).get(0).baseline();

        assertThat(result.totalPrincipalPaidMinor()).isEqualTo(1L);
        assertThat(result.totalInterestPaidMinor()).isEqualTo(1L);
        assertThat(result.totalPaidMinor()).isEqualTo(2L);
    }

    @Test
    void excludesFlexibleRateLoansFromFixedRateProjection() {
        LoanEntity loan = loan("flexible", "u1", "INR", 100_000L, 100_000L,
                "12.00", 10_000L, 12, true);
        givenLoans("u1", List.of(loan));

        var plan = service.buildPlans("u1", 0).get(0);

        assertThat(plan.baseline()).isNull();
        assertThat(plan.excludedFromOptimization()).singleElement()
                .satisfies(i -> assertThat(i.exclusionReason()).contains("Flexible-rate"));
    }

    @Test
    void stopsAtMaximumHorizonAndKeepsCurrencyGroupsSeparate() {
        LoanEntity longLoan = loan("long", "u1", "INR", 1_000L, 1_000L,
                "0.00", 1L, 0);
        LoanEntity jpy = loan("jpy", "u1", "JPY", 100L, 100L,
                "0.00", 100L, 12);
        LoanEntity kwd = loan("kwd", "u1", "KWD", 1_000L, 1_000L,
                "0.00", 1_000L, 12);
        givenLoans("u1", List.of(longLoan, jpy, kwd));

        var plans = service.buildPlans("u1", 0);

        assertThat(plans).extracting(p -> p.currencyCode()).containsExactly("INR", "JPY", "KWD");
        var inr = plans.get(0).baseline();
        assertThat(inr.totalMonths()).isEqualTo(DebtPlannerService.MAX_SIMULATION_MONTHS);
        assertThat(inr.completedWithinHorizon()).isFalse();
        assertThat(inr.totalPrincipalPaidMinor()).isEqualTo(600L);
        assertThat(inr.totalPaidMinor()).isEqualTo(600L);
        assertThat(inr.totalPaidMinor())
                .isEqualTo(inr.totalPrincipalPaidMinor() + inr.totalInterestPaidMinor());
        assertThat(plans.get(1).baseline().totalPrincipalPaidMinor()).isEqualTo(100L);
        assertThat(plans.get(2).baseline().totalPrincipalPaidMinor()).isEqualTo(1_000L);
    }

    @Test
    void appliesCurrencySpecificMinorUnitExtrasAndRejectsAmbiguousLegacyAmount() {
        LoanEntity inr = loan("inr", "u1", "INR", 100_000L, 100_000L,
                "0.00", 10_000L, 12);
        LoanEntity jpy = loan("jpy", "u1", "JPY", 100_000L, 100_000L,
                "0.00", 10_000L, 12);
        givenLoans("u1", List.of(inr, jpy));

        var plans = service.buildPlans("u1", Map.of("INR", 10_000L, "JPY", 100L));

        assertThat(plans).extracting(p -> p.currencyCode()).containsExactly("INR", "JPY");
        assertThat(plans.get(0).extraMonthlyPaymentAssumedMinor()).isEqualTo(10_000L);
        assertThat(plans.get(1).extraMonthlyPaymentAssumedMinor()).isEqualTo(100L);
        assertThatThrownBy(() -> service.buildPlans("u1", 100L))
                .isInstanceOf(IllegalArgumentException.class)
                .hasMessageContaining("ambiguous");
    }

    private void givenLoans(String ownerId, List<LoanEntity> loans) {
        when(loanRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDesc(ownerId))
                .thenReturn(loans);
        when(loanRepository.repaymentTotals(eq(ownerId), anyList())).thenReturn(List.of());
    }

    private static LoanEntity loan(
            String id, String ownerId, String currency, long principalMinor, long outstandingMinor,
            String apr, long emiMinor, int termMonths) {
        return loan(id, ownerId, currency, principalMinor, outstandingMinor, apr, emiMinor, termMonths, false);
    }

    private static LoanEntity loan(
            String id, String ownerId, String currency, long principalMinor, long outstandingMinor,
            String apr, long emiMinor, int termMonths, boolean flexibleInterest) {
        LoanEntity loan = new LoanEntity(
                id, ownerId, "account-" + currency, id, LoanType.BORROWED,
                principalMinor, currency, new BigDecimal(apr), flexibleInterest, termMonths, emiMinor,
                LocalDate.of(2025, 1, 1), LoanStatus.ACTIVE);
        loan.setOutstandingMinor(outstandingMinor);
        return loan;
    }
}
