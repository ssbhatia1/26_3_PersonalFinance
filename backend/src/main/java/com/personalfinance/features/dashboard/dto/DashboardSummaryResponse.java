package com.personalfinance.features.dashboard.dto;

import com.personalfinance.features.financialgoals.dto.FinancialGoalSummaryResponse;
import com.personalfinance.features.investments.dto.InvestmentSummaryResponse;

import java.time.LocalDate;

public record DashboardSummaryResponse(LocalDate startDate, LocalDate endDate,
                                       AccountSummaryResponse accounts,
                                       IncomeExpenseSummaryResponse incomeExpenses,
                                       BudgetSummaryResponse budgets,
                                       LoanSummaryResponse loans,
                                       InvestmentSummaryResponse investments,
                                       FinancialGoalSummaryResponse financialGoals,
                                       TransactionSummaryResponse transactions,
                                       boolean netWorthAvailable,
                                       String netWorthUnavailableReason) { }
