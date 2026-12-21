package com.personalfinance.features.dashboard.service;

import com.personalfinance.features.accounts.dto.AccountResponse;
import com.personalfinance.features.accounts.entity.AccountStatus;
import com.personalfinance.features.accounts.service.AccountService;
import com.personalfinance.features.budgets.dto.BudgetResponse;
import com.personalfinance.features.budgets.service.BudgetService;
import com.personalfinance.features.dashboard.dto.AccountSummaryResponse;
import com.personalfinance.features.dashboard.dto.BudgetSummaryResponse;
import com.personalfinance.features.dashboard.dto.DashboardSummaryResponse;
import com.personalfinance.features.dashboard.dto.IncomeExpenseSummaryResponse;
import com.personalfinance.features.dashboard.dto.LoanSummaryResponse;
import com.personalfinance.features.dashboard.dto.RecentTransactionResponse;
import com.personalfinance.features.dashboard.dto.TransactionSummaryResponse;
import com.personalfinance.features.dashboard.repository.DashboardReadRepository;
import com.personalfinance.features.financialgoals.dto.FinancialGoalSummaryResponse;
import com.personalfinance.features.financialgoals.service.FinancialGoalService;
import com.personalfinance.features.investments.dto.InvestmentSummaryResponse;
import com.personalfinance.features.investments.service.InvestmentService;
import com.personalfinance.features.loans.entity.LoanType;
import com.personalfinance.features.loans.service.LoanService;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.BigInteger;
import java.math.RoundingMode;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

@Service
public class DashboardService {
    private static final BigInteger ZERO = BigInteger.ZERO;
    private static final BigDecimal HUNDRED = BigDecimal.valueOf(100);
    private static final String NET_WORTH_UNAVAILABLE = "Account types do not define asset/liability treatment, and account balances may overlap linked investments and loans.";

    private final DashboardReadRepository dashboardReadRepository;
    private final AccountService accountService;
    private final BudgetService budgetService;
    private final LoanService loanService;
    private final InvestmentService investmentService;
    private final FinancialGoalService financialGoalService;

    public DashboardService(DashboardReadRepository dashboardReadRepository, AccountService accountService,
                            BudgetService budgetService, LoanService loanService,
                            InvestmentService investmentService, FinancialGoalService financialGoalService) {
        this.dashboardReadRepository = dashboardReadRepository;
        this.accountService = accountService;
        this.budgetService = budgetService;
        this.loanService = loanService;
        this.investmentService = investmentService;
        this.financialGoalService = financialGoalService;
    }

    @Transactional(readOnly = true)
    public DashboardSummaryResponse summary(String ownerId, LocalDate requestedStart, LocalDate requestedEnd) {
        DateRange range = dateRange(requestedStart, requestedEnd);
        return new DashboardSummaryResponse(range.start(), range.end(), accountSummary(ownerId),
                incomeExpenseSummary(ownerId, range), budgetSummary(ownerId), loanSummary(ownerId),
                investmentService.summary(ownerId), financialGoalService.summary(ownerId),
                recentTransactions(ownerId, range, 10), false, NET_WORTH_UNAVAILABLE);
    }

    @Transactional(readOnly = true)
    public AccountSummaryResponse accounts(String ownerId) { return accountSummary(ownerId); }

    @Transactional(readOnly = true)
    public IncomeExpenseSummaryResponse incomeExpenses(String ownerId, LocalDate requestedStart,
                                                       LocalDate requestedEnd) {
        return incomeExpenseSummary(ownerId, dateRange(requestedStart, requestedEnd));
    }

    @Transactional(readOnly = true)
    public TransactionSummaryResponse recentTransactions(String ownerId, LocalDate requestedStart,
                                                         LocalDate requestedEnd, int limit) {
        if (limit < 1 || limit > 100) throw new IllegalArgumentException("Recent transaction limit must be from 1 to 100");
        return recentTransactions(ownerId, dateRange(requestedStart, requestedEnd), limit);
    }

    private AccountSummaryResponse accountSummary(String ownerId) {
        List<AccountResponse> accounts = accountService.list(ownerId);
        Map<String, BigInteger> balances = new TreeMap<>();
        List<AccountSummaryResponse.AccountBalance> accountRows = new ArrayList<>(accounts.size());
        long active = 0;
        for (AccountResponse account : accounts) {
            if (account.status() == AccountStatus.ACTIVE) active++;
            balances.merge(account.currencyCode(), BigInteger.valueOf(account.currentBalanceMinor()), BigInteger::add);
            accountRows.add(new AccountSummaryResponse.AccountBalance(account.id(), account.name(), account.type(),
                    account.status().value(), account.currencyCode(), account.currentBalanceMinor()));
        }
        List<AccountSummaryResponse.CurrencyBalance> totals = balances.entrySet().stream()
                .map(entry -> new AccountSummaryResponse.CurrencyBalance(entry.getKey(), entry.getValue())).toList();
        return new AccountSummaryResponse(accounts.size(), active, accountRows, totals);
    }

    private IncomeExpenseSummaryResponse incomeExpenseSummary(String ownerId, DateRange range) {
        var totals = dashboardReadRepository.incomeExpenseTotals(ownerId, range.start(), range.end()).stream()
                .map(row -> new IncomeExpenseSummaryResponse.CurrencyFlow(row.currencyCode(), row.incomeMinor(),
                        row.expenseMinor(), row.incomeMinor().subtract(row.expenseMinor()),
                        row.incomeCount(), row.expenseCount())).toList();
        var categorySpending = dashboardReadRepository.categorySpending(ownerId, range.start(), range.end()).stream()
                .map(row -> new IncomeExpenseSummaryResponse.CategorySpending(row.currencyCode(), row.categoryId(),
                        row.categoryName(), row.expenseMinor())).toList();
        var monthlyTrend = dashboardReadRepository.monthlyTrends(ownerId, range.start(), range.end()).stream()
                .map(row -> new IncomeExpenseSummaryResponse.MonthlyTrend(row.month(), row.currencyCode(),
                        row.incomeMinor(), row.expenseMinor())).toList();
        return new IncomeExpenseSummaryResponse(range.start(), range.end(), totals, categorySpending, monthlyTrend);
    }

    private BudgetSummaryResponse budgetSummary(String ownerId) {
        LocalDate today = LocalDate.now();
        Map<String, BudgetAccumulator> byCurrency = new TreeMap<>();
        List<BudgetSummaryResponse.BudgetItem> activeBudgets = new ArrayList<>();
        for (BudgetResponse budget : budgetService.list(ownerId)) {
            if (budget.startDate().isAfter(today) || budget.endDate().isBefore(today)) continue;
            boolean exceeded = budget.spentMinor() > budget.amountLimitMinor();
            BigInteger limit = BigInteger.valueOf(budget.amountLimitMinor());
            BigInteger spent = BigInteger.valueOf(budget.spentMinor());
            BigInteger remaining = limit.subtract(spent).max(ZERO);
            BigDecimal utilization = percentage(spent, limit);
            activeBudgets.add(new BudgetSummaryResponse.BudgetItem(budget.id(), budget.name(),
                    budget.scope().value(), budget.periodType().value(), budget.currencyCode(),
                    budget.amountLimitMinor(), budget.spentMinor(), remaining.longValueExact(), utilization, exceeded));
            byCurrency.computeIfAbsent(budget.currencyCode(), ignored -> new BudgetAccumulator())
                    .add(limit, spent, exceeded);
        }
        List<BudgetSummaryResponse.CurrencyBudgetSummary> currencySummaries = byCurrency.entrySet().stream()
                .map(entry -> {
                    BudgetAccumulator value = entry.getValue();
                    return new BudgetSummaryResponse.CurrencyBudgetSummary(entry.getKey(), value.count,
                            value.limit, value.spent, value.limit.subtract(value.spent).max(ZERO),
                            percentage(value.spent, value.limit), value.exceededCount);
                }).toList();
        return new BudgetSummaryResponse(activeBudgets.size(), currencySummaries, activeBudgets);
    }

    private LoanSummaryResponse loanSummary(String ownerId) {
        var loans = loanService.summaries(ownerId);
        Map<String, LoanAccumulator> byCurrency = new TreeMap<>();
        for (com.personalfinance.features.loans.dto.LoanSummaryResponse loan : loans) {
            LoanAccumulator totals = byCurrency.computeIfAbsent(loan.currencyCode(), ignored -> new LoanAccumulator());
            totals.loanCount++;
            totals.principalRepaid = totals.principalRepaid.add(loan.principalRepaidMinor());
            if (loan.loanType() == LoanType.BORROWED) {
                totals.borrowedCount++;
                totals.borrowedOutstanding = totals.borrowedOutstanding.add(
                        BigInteger.valueOf(loan.outstandingPrincipalMinor()));
            } else {
                totals.lentCount++;
                totals.lentOutstanding = totals.lentOutstanding.add(
                        BigInteger.valueOf(loan.outstandingPrincipalMinor()));
            }
        }
        List<LoanSummaryResponse.CurrencyLoanSummary> summary = byCurrency.entrySet().stream().map(entry -> {
            LoanAccumulator value = entry.getValue();
            return new LoanSummaryResponse.CurrencyLoanSummary(entry.getKey(), value.borrowedCount,
                    value.lentCount, value.borrowedOutstanding, value.lentOutstanding, value.principalRepaid);
        }).toList();
        return new LoanSummaryResponse(loans.size(), summary);
    }

    private TransactionSummaryResponse recentTransactions(String ownerId, DateRange range, int limit) {
        List<RecentTransactionResponse> recent = dashboardReadRepository
                .recentTransactions(ownerId, range.start(), range.end(), limit).stream()
                .map(row -> new RecentTransactionResponse(row.id(), row.occurredAtUtc(), row.localDate(),
                        row.timezoneId(), row.description(), row.categoryId(), row.categoryName(), row.accountId(),
                        row.accountName(), row.destinationAccountId(), row.type(), row.status(), row.amountMinor(),
                        row.currencyCode())).toList();
        return new TransactionSummaryResponse(limit, recent.size(), recent);
    }

    private static DateRange dateRange(LocalDate requestedStart, LocalDate requestedEnd) {
        LocalDate today = LocalDate.now();
        LocalDate start = requestedStart == null ? YearMonth.from(today).atDay(1) : requestedStart;
        LocalDate end = requestedEnd == null ? today : requestedEnd;
        if (start.isAfter(end)) throw new IllegalArgumentException("startDate must not be after endDate");
        return new DateRange(start, end);
    }

    private static BigDecimal percentage(BigInteger part, BigInteger total) {
        if (total.signum() == 0) return BigDecimal.ZERO.setScale(2);
        return new BigDecimal(part).multiply(HUNDRED).divide(new BigDecimal(total), 2, RoundingMode.HALF_UP);
    }

    private record DateRange(LocalDate start, LocalDate end) { }

    private static final class BudgetAccumulator {
        private long count;
        private long exceededCount;
        private BigInteger limit = ZERO;
        private BigInteger spent = ZERO;
        void add(BigInteger amountLimit, BigInteger amountSpent, boolean exceeded) {
            count++;
            if (exceeded) exceededCount++;
            limit = limit.add(amountLimit);
            spent = spent.add(amountSpent);
        }
    }

    private static final class LoanAccumulator {
        private long loanCount;
        private long borrowedCount;
        private long lentCount;
        private BigInteger borrowedOutstanding = ZERO;
        private BigInteger lentOutstanding = ZERO;
        private BigInteger principalRepaid = ZERO;
    }
}
