package com.personalfinance.features.budgets.repository;

import com.personalfinance.features.budgets.entity.BudgetEntity;

public record BudgetSpendRow(BudgetEntity budget, Long spentMinor) { }
