package com.personalfinance.features.dashboard;

import com.personalfinance.features.accounts.dto.AccountResponse;
import com.personalfinance.features.accounts.entity.AccountStatus;
import com.personalfinance.features.accounts.service.AccountService;
import com.personalfinance.features.budgets.dto.BudgetResponse;
import com.personalfinance.features.budgets.entity.BudgetPeriodType;
import com.personalfinance.features.budgets.entity.BudgetScope;
import com.personalfinance.features.budgets.service.BudgetService;
import com.personalfinance.features.dashboard.repository.DashboardReadRepository;
import com.personalfinance.features.dashboard.service.DashboardService;
import com.personalfinance.features.financialgoals.dto.FinancialGoalSummaryResponse;
import com.personalfinance.features.financialgoals.service.FinancialGoalService;
import com.personalfinance.features.investments.dto.InvestmentSummaryResponse;
import com.personalfinance.features.investments.service.InvestmentService;
import com.personalfinance.features.loans.dto.LoanSummaryResponse;
import com.personalfinance.features.loans.entity.LoanStatus;
import com.personalfinance.features.loans.entity.LoanType;
import com.personalfinance.features.loans.service.LoanService;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.math.BigDecimal;
import java.math.BigInteger;
import java.time.LocalDate;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class DashboardServiceTest {
    @Mock private DashboardReadRepository readRepository;
    @Mock private AccountService accountService;
    @Mock private BudgetService budgetService;
    @Mock private LoanService loanService;
    @Mock private InvestmentService investmentService;
    @Mock private FinancialGoalService financialGoalService;
    @InjectMocks private DashboardService service;

    @Test
    void incomeExpenseAndNetCashFlowRemainSeparateByCurrency() {
        LocalDate start = LocalDate.of(2026, 1, 1), end = LocalDate.of(2026, 1, 31);
        when(readRepository.incomeExpenseTotals("owner", start, end)).thenReturn(List.of(
                new DashboardReadRepository.FlowTotal("INR", BigInteger.valueOf(800), BigInteger.ZERO, 1, 0),
                new DashboardReadRepository.FlowTotal("USD", BigInteger.valueOf(5_000),
                        BigInteger.valueOf(2_000), 2, 1)));
        when(readRepository.categorySpending("owner", start, end)).thenReturn(List.of(
                new DashboardReadRepository.CategoryTotal("USD", "food", "Food", BigInteger.valueOf(2_000))));
        when(readRepository.monthlyTrends("owner", start, end)).thenReturn(List.of(
                new DashboardReadRepository.MonthlyTotal("2026-01", "USD", BigInteger.valueOf(5_000),
                        BigInteger.valueOf(2_000))));

        var response = service.incomeExpenses("owner", start, end);

        assertEquals(BigInteger.valueOf(3_000), response.byCurrency().get(1).netCashFlowMinor());
        assertEquals(BigInteger.valueOf(800), response.byCurrency().get(0).incomeMinor());
        assertEquals("Food", response.categorySpending().getFirst().categoryName());
        assertEquals("2026-01", response.monthlyTrend().getFirst().month());
    }

    @Test
    void buildsCurrencySafeDashboardSnapshotsAndMarksNetWorthUnavailable() {
        LocalDate today = LocalDate.now();
        when(accountService.list("owner")).thenReturn(List.of(
                account("a", "USD", 5_000, AccountStatus.ACTIVE),
                account("b", "USD", -1_000, AccountStatus.CLOSED),
                account("c", "INR", 8_000, AccountStatus.ACTIVE)));
        when(readRepository.incomeExpenseTotals("owner", today.withDayOfMonth(1), today))
                .thenReturn(List.of());
        when(readRepository.categorySpending("owner", today.withDayOfMonth(1), today)).thenReturn(List.of());
        when(readRepository.monthlyTrends("owner", today.withDayOfMonth(1), today)).thenReturn(List.of());
        when(readRepository.recentTransactions("owner", today.withDayOfMonth(1), today, 10)).thenReturn(List.of());
        when(budgetService.list("owner")).thenReturn(List.of(new BudgetResponse("budget", "Monthly",
                BudgetScope.OVERALL, BudgetPeriodType.MONTHLY, null, null, 10_000, "USD", today.withDayOfMonth(1),
                today.withDayOfMonth(1).plusMonths(1).minusDays(1), false, 12_000, 0,
                new BigDecimal("120.00"), null, null)));
        when(loanService.summaries("owner")).thenReturn(List.of(
                new LoanSummaryResponse("loan", LoanType.BORROWED, LoanStatus.ACTIVE, "USD",
                        20_000, 15_000, BigInteger.valueOf(5_000), BigInteger.valueOf(5_000), BigInteger.ZERO)));
        when(investmentService.summary("owner")).thenReturn(new InvestmentSummaryResponse(0, 0, List.of()));
        when(financialGoalService.summary("owner")).thenReturn(
                new FinancialGoalSummaryResponse(0, 0, 0, 0, List.of()));

        var response = service.summary("owner", null, null);

        assertEquals(3, response.accounts().accountCount());
        assertEquals(2, response.accounts().activeAccountCount());
        assertEquals(2, response.accounts().balancesByCurrency().size());
        assertEquals(BigInteger.valueOf(4_000), response.accounts().balancesByCurrency().get(1).balanceMinor());
        assertEquals(1, response.budgets().activeBudgetCount());
        assertEquals(1, response.budgets().byCurrency().getFirst().exceededBudgetCount());
        assertEquals(BigInteger.valueOf(15_000), response.loans().byCurrency().getFirst().borrowedOutstandingMinor());
        assertFalse(response.netWorthAvailable());
    }

    @Test
    void rejectsReversedDateRangeAndInvalidRecentLimit() {
        assertThrows(IllegalArgumentException.class, () -> service.incomeExpenses("owner",
                LocalDate.of(2026, 2, 1), LocalDate.of(2026, 1, 1)));
        assertThrows(IllegalArgumentException.class, () -> service.recentTransactions("owner", null, null, 0));
    }

    private static AccountResponse account(String id, String currency, long balance, AccountStatus status) {
        return new AccountResponse(id, id, "Bank Account", null, null, 0, balance, currency, status,
                0, BigDecimal.ZERO, null, null, null, null);
    }
}
