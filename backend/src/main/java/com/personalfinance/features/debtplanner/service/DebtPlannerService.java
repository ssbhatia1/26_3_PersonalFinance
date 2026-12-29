package com.personalfinance.features.debtplanner.service;

import com.personalfinance.features.debtplanner.dto.DebtPlannerDtos.CurrencyDebtPlanResponse;
import com.personalfinance.features.debtplanner.dto.DebtPlannerDtos.DebtLoanSummaryItem;
import com.personalfinance.features.debtplanner.dto.DebtPlannerDtos.DebtPayoffScheduleItem;
import com.personalfinance.features.debtplanner.dto.DebtPlannerDtos.DebtStrategyComparison;
import com.personalfinance.features.loans.entity.LoanEntity;
import com.personalfinance.features.loans.repository.LoanRepository;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.MathContext;
import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

@Service
public class DebtPlannerService {
    public static final int MAX_SIMULATION_MONTHS = 600;
    private final LoanRepository loanRepository;

    public DebtPlannerService(LoanRepository loanRepository) {
        this.loanRepository = loanRepository;
    }

    @Transactional(readOnly = true)
    public List<CurrencyDebtPlanResponse> buildPlans(String ownerId, long extraMonthlyPaymentMinor) {
        if (extraMonthlyPaymentMinor < 0) {
            throw new IllegalArgumentException("Extra monthly payment cannot be negative");
        }
        return buildPlansInternal(ownerId, Map.of(), extraMonthlyPaymentMinor);
    }

    @Transactional(readOnly = true)
    public List<CurrencyDebtPlanResponse> buildPlans(
            String ownerId, Map<String, Long> extraMonthlyPaymentMinorByCurrency) {
        Map<String, Long> normalizedPayments = new TreeMap<>();
        if (extraMonthlyPaymentMinorByCurrency != null) {
            for (Map.Entry<String, Long> entry : extraMonthlyPaymentMinorByCurrency.entrySet()) {
                String currency = entry.getKey() == null ? "" : entry.getKey().trim().toUpperCase();
                Long amount = entry.getValue();
                if (!currency.matches("[A-Z]{3}") || amount == null || amount < 0) {
                    throw new IllegalArgumentException("Currency-specific extra payments require a 3-letter currency code and non-negative minor units");
                }
                if (normalizedPayments.putIfAbsent(currency, amount) != null) {
                    throw new IllegalArgumentException("Duplicate currency in extra monthly payments: " + currency);
                }
            }
        }
        return buildPlansInternal(ownerId, normalizedPayments, null);
    }

    private List<CurrencyDebtPlanResponse> buildPlansInternal(
            String ownerId, Map<String, Long> extraPaymentsByCurrency, Long legacyExtraPaymentMinor) {
        List<LoanEntity> loans = loanRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDesc(ownerId);
        if (loans.isEmpty()) {
            if (!extraPaymentsByCurrency.isEmpty()) {
                throw new IllegalArgumentException("Currency-specific extra payment supplied without any loans");
            }
            return List.of();
        }

        List<String> portfolioCurrencies = loans.stream()
                .map(loan -> loan.getCurrencyCode().trim().toUpperCase())
                .distinct()
                .toList();
        if (legacyExtraPaymentMinor != null && legacyExtraPaymentMinor > 0 && portfolioCurrencies.size() > 1) {
            throw new IllegalArgumentException(
                    "A single minor-unit amount is ambiguous for a multi-currency portfolio; use currency-specific payments");
        }
        for (String requestedCurrency : extraPaymentsByCurrency.keySet()) {
            if (!portfolioCurrencies.contains(requestedCurrency)) {
                throw new IllegalArgumentException("No loan uses currency " + requestedCurrency);
            }
        }

        Map<String, Long> historicalRepaidByLoan = new HashMap<>();
        List<String> loanIds = loans.stream().map(LoanEntity::getId).toList();
        for (Object[] row : loanRepository.repaymentTotals(ownerId, loanIds)) {
            if (row[0] != null && row[1] instanceof Number num) {
                historicalRepaidByLoan.put(row[0].toString(), num.longValue());
            }
        }

        Map<String, List<DebtLoanSummaryItem>> byCurrency = new TreeMap<>();
        for (LoanEntity loan : loans) {
            String currency = loan.getCurrencyCode().trim().toUpperCase();
            Eligibility eligibility = evaluateEligibility(loan);
            DebtLoanSummaryItem item = new DebtLoanSummaryItem(
                    loan.getId(),
                    loan.getBorrowerLenderName(),
                    loan.getAccountId(),
                    currency,
                    loan.getLoanType().value(),
                    loan.getStatus().value(),
                    loan.getPrincipalMinor(),
                    loan.getOutstandingMinor(),
                    loan.getInterestRate(),
                    loan.getTermMonths(),
                    eligibility.minMonthlyPaymentMinor(),
                    eligibility.source(),
                    historicalRepaidByLoan.getOrDefault(loan.getId(), 0L),
                    eligibility.eligible(),
                    eligibility.reason()
            );
            byCurrency.computeIfAbsent(currency, k -> new ArrayList<>()).add(item);
        }

        List<CurrencyDebtPlanResponse> result = new ArrayList<>();
        for (Map.Entry<String, List<DebtLoanSummaryItem>> entry : byCurrency.entrySet()) {
            String currency = entry.getKey();
            long extraMonthlyPaymentMinor = legacyExtraPaymentMinor != null
                    ? legacyExtraPaymentMinor
                    : extraPaymentsByCurrency.getOrDefault(currency, 0L);
            List<DebtLoanSummaryItem> items = entry.getValue();
            long borrowedMinor = 0;
            long lentMinor = 0;
            int activeBorrowed = 0;
            int activeLent = 0;
            int closed = 0;

            for (DebtLoanSummaryItem item : items) {
                if (!"active".equals(item.status())) {
                    closed++;
                    continue;
                }
                if ("borrowed".equals(item.loanType())) {
                    activeBorrowed++;
                    borrowedMinor += item.outstandingMinor();
                } else {
                    activeLent++;
                    lentMinor += item.outstandingMinor();
                }
            }

            List<DebtLoanSummaryItem> eligible = items.stream()
                    .filter(DebtLoanSummaryItem::eligibleForOptimization)
                    .toList();
            List<DebtLoanSummaryItem> excluded = items.stream()
                    .filter(i -> "borrowed".equals(i.loanType()) && "active".equals(i.status()) && !i.eligibleForOptimization())
                    .toList();

            DebtStrategyComparison baseline = null;
            DebtStrategyComparison avalanche = null;
            DebtStrategyComparison snowball = null;
            String recommended = null;
            String reason;

            if (eligible.isEmpty()) {
                reason = activeBorrowed == 0
                        ? "No active borrowed liabilities exist in " + currency + "."
                        : "Active borrowed liabilities lack valid amortizing payment or interest terms for simulation.";
            } else {
                baseline = simulate("baseline", currency, eligible, 0L, null);
                avalanche = simulate("avalanche", currency, eligible, extraMonthlyPaymentMinor, baseline);
                snowball = simulate("snowball", currency, eligible, extraMonthlyPaymentMinor, baseline);
                if (avalanche.totalInterestPaidMinor() < snowball.totalInterestPaidMinor()) {
                    recommended = "avalanche";
                    long saved = snowball.totalInterestPaidMinor() - avalanche.totalInterestPaidMinor();
                    reason = "Avalanche saves " + saved + " minor units in projected interest vs Snowball.";
                } else if (snowball.totalInterestPaidMinor() < avalanche.totalInterestPaidMinor()) {
                    recommended = "snowball";
                    long saved = avalanche.totalInterestPaidMinor() - snowball.totalInterestPaidMinor();
                    reason = "Snowball saves " + saved + " minor units in projected interest while clearing smaller balances sooner.";
                } else {
                    recommended = "equivalent";
                    reason = "Avalanche and Snowball incur equal projected interest in minor units.";
                }
            }

            result.add(new CurrencyDebtPlanResponse(
                    currency,
                    borrowedMinor,
                    lentMinor,
                    activeBorrowed,
                    activeLent,
                    closed,
                    extraMonthlyPaymentMinor,
                    items,
                    excluded,
                    baseline,
                    avalanche,
                    snowball,
                    recommended,
                    reason,
                    List.of(
                            "Hypothetical simulation based solely on stored outstanding balance, APR, and EMI.",
                            "Monthly interest accrued as round(balance_minor * (APR / 100 / 12)) in " + currency + " minor units.",
                            "Freed minimum payments roll over only under Avalanche and Snowball comparisons.",
                            "Flexible-rate loans are excluded; fees, late penalties, and prepayment charges are not modeled."
                    )
            ));
        }
        return result;
    }

    private Eligibility evaluateEligibility(LoanEntity loan) {
        if (!"borrowed".equals(loan.getLoanType().value()) || !"active".equals(loan.getStatus().value())) {
            return new Eligibility(false, 0L, "unavailable", null);
        }
        if (loan.isFlexibleInterest()) {
            return new Eligibility(false, 0L, "unavailable",
                    "Flexible-rate loans are not supported by the fixed-rate simulation.");
        }
        long outstandingMinor = loan.getOutstandingMinor();
        if (outstandingMinor <= 0) {
            return new Eligibility(false, 0L, "unavailable", "Outstanding balance is zero.");
        }
        BigDecimal apr = loan.getInterestRate() == null ? BigDecimal.ZERO : loan.getInterestRate();
        if (apr.compareTo(BigDecimal.ZERO) < 0) {
            return new Eligibility(false, 0L, "unavailable", "Interest rate cannot be negative.");
        }

        long minPaymentMinor;
        String source;
        if (loan.getEmiAmountMinor() > 0) {
            minPaymentMinor = loan.getEmiAmountMinor();
            source = "stored_emi";
        } else if (loan.getPrincipalMinor() > 0 && loan.getTermMonths() > 0) {
            minPaymentMinor = deriveReducingEmiMinor(loan.getPrincipalMinor(), apr, loan.getTermMonths());
            source = "derived_reducing_emi";
        } else {
            return new Eligibility(false, 0L, "unavailable", "Neither EMI nor principal/term exists.");
        }

        if (minPaymentMinor <= 0) {
            return new Eligibility(false, 0L, source, "Minimum monthly payment rounds to zero.");
        }

        long firstInterest = monthlyInterestMinor(outstandingMinor, apr);
        if (apr.compareTo(BigDecimal.ZERO) > 0 && minPaymentMinor <= firstInterest) {
            return new Eligibility(false, minPaymentMinor, source,
                    "Minimum payment does not cover first-month accrued interest (non-amortizing).");
        }
        return new Eligibility(true, minPaymentMinor, source, null);
    }

    private static long deriveReducingEmiMinor(long principalMinor, BigDecimal aprPercent, int termMonths) {
        if (aprPercent.compareTo(BigDecimal.ZERO) == 0) {
            return BigDecimal.valueOf(principalMinor)
                    .divide(BigDecimal.valueOf(termMonths), 0, RoundingMode.HALF_UP)
                    .longValue();
        }
        BigDecimal monthlyRate = aprPercent.divide(BigDecimal.valueOf(1200), 12, RoundingMode.HALF_UP);
        BigDecimal onePlusR = BigDecimal.ONE.add(monthlyRate);
        BigDecimal powFactor = onePlusR.pow(termMonths, MathContext.DECIMAL128);
        BigDecimal numerator = BigDecimal.valueOf(principalMinor).multiply(monthlyRate).multiply(powFactor);
        BigDecimal denominator = powFactor.subtract(BigDecimal.ONE);
        return numerator.divide(denominator, 0, RoundingMode.HALF_UP).longValue();
    }

    private DebtStrategyComparison simulate(
            String strategy,
            String currencyCode,
            List<DebtLoanSummaryItem> eligible,
            long extraMonthlyPaymentMinor,
            DebtStrategyComparison baseline
    ) {
        List<SimState> states = new ArrayList<>();
        long initialMinimums = 0;
        for (DebtLoanSummaryItem item : eligible) {
            states.add(new SimState(item));
            initialMinimums += item.minimumMonthlyPaymentMinor();
        }

        long rolloverBudget = initialMinimums + ("baseline".equals(strategy) ? 0L : extraMonthlyPaymentMinor);
        List<String> payoffOrder = new ArrayList<>();
        int month = 0;

        while (month < MAX_SIMULATION_MONTHS && states.stream().anyMatch(s -> s.remainingMinor > 0)) {
            month++;
            long budget = "baseline".equals(strategy) ? 0L : rolloverBudget;

            for (SimState s : states) {
                if (s.remainingMinor <= 0) continue;
                long interest = monthlyInterestMinor(s.remainingMinor, s.loan.interestRate());
                s.pendingInterestMinor = interest;
                s.totalInterestMinor += interest;
                if ("baseline".equals(strategy)) {
                    budget += s.loan.minimumMonthlyPaymentMinor();
                }
            }

            for (SimState s : states) {
                if (s.remainingMinor <= 0) continue;
                long due = s.remainingMinor + s.pendingInterestMinor;
                long pay = Math.min(Math.min(s.loan.minimumMonthlyPaymentMinor(), due), budget);
                s.apply(pay, month, payoffOrder);
                budget -= pay;
            }

            if (!"baseline".equals(strategy) && budget > 0) {
                Comparator<SimState> comparator = "avalanche".equals(strategy)
                        ? Comparator.<SimState, BigDecimal>comparing(s -> s.loan.interestRate()).reversed()
                                .thenComparingLong(s -> s.remainingMinor)
                                .thenComparing(s -> s.loan.loanId())
                        : Comparator.<SimState>comparingLong(s -> s.remainingMinor)
                                .thenComparing(s -> s.loan.interestRate(), Comparator.reverseOrder())
                                .thenComparing(s -> s.loan.loanId());

                List<SimState> prioritized = states.stream()
                        .filter(s -> s.remainingMinor > 0)
                        .sorted(comparator)
                        .toList();
                for (SimState s : prioritized) {
                    if (budget <= 0) break;
                    long pay = Math.min(s.remainingMinor, budget);
                    s.apply(pay, month, payoffOrder);
                    budget -= pay;
                }
            }
        }

        boolean completed = states.stream().allMatch(s -> s.remainingMinor == 0);
        long totalPrincipal = 0;
        long totalInterest = 0;
        long totalPaid = 0;
        List<DebtPayoffScheduleItem> items = new ArrayList<>();
        for (SimState s : states) {
            totalPrincipal += s.totalPrincipalPaidMinor;
            totalInterest += s.totalInterestMinor;
            totalPaid += s.totalPaidMinor;
            items.add(new DebtPayoffScheduleItem(
                    s.loan.loanId(),
                    s.loan.borrowerLenderName(),
                    s.loan.outstandingMinor(),
                    s.loan.interestRate(),
                    s.loan.minimumMonthlyPaymentMinor(),
                    s.payoffMonth == null ? MAX_SIMULATION_MONTHS : s.payoffMonth,
                    s.totalInterestMinor,
                    s.totalPaidMinor
            ));
        }

        int baseMonths = baseline == null ? month : baseline.totalMonths();
        long baseInterest = baseline == null ? totalInterest : baseline.totalInterestPaidMinor();

        return new DebtStrategyComparison(
                strategy,
                currencyCode,
                month,
                Math.max(0, baseMonths - month),
                totalPrincipal,
                totalInterest,
                Math.max(0L, baseInterest - totalInterest),
                totalPaid,
                completed,
                payoffOrder,
                items
        );
    }

    private static long monthlyInterestMinor(long balanceMinor, BigDecimal aprPercent) {
        if (balanceMinor <= 0 || aprPercent == null || aprPercent.compareTo(BigDecimal.ZERO) <= 0) {
            return 0L;
        }
        return BigDecimal.valueOf(balanceMinor)
                .multiply(aprPercent)
                .divide(BigDecimal.valueOf(1200), 0, RoundingMode.HALF_UP)
                .longValue();
    }

    private record Eligibility(boolean eligible, long minMonthlyPaymentMinor, String source, String reason) { }

    private static final class SimState {
        final DebtLoanSummaryItem loan;
        long remainingMinor;
        long pendingInterestMinor;
        long totalInterestMinor;
        long totalPaidMinor;
        long totalPrincipalPaidMinor;
        Integer payoffMonth;

        SimState(DebtLoanSummaryItem loan) {
            this.loan = loan;
            this.remainingMinor = loan.outstandingMinor();
        }

        void apply(long payMinor, int month, List<String> payoffOrder) {
            if (payMinor <= 0) return;
            long coverInterest = Math.min(payMinor, pendingInterestMinor);
            pendingInterestMinor -= coverInterest;
            long coverPrincipal = Math.min(payMinor - coverInterest, remainingMinor);
            remainingMinor -= coverPrincipal;
            if (pendingInterestMinor > 0) {
                remainingMinor += pendingInterestMinor;
                pendingInterestMinor = 0;
            }
            totalPaidMinor += payMinor;
            totalPrincipalPaidMinor += coverPrincipal;
            if (remainingMinor == 0 && payoffMonth == null) {
                payoffMonth = month;
                payoffOrder.add(loan.loanId());
            }
        }
    }
}
