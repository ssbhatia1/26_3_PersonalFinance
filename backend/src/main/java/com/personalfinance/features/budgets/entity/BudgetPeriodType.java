package com.personalfinance.features.budgets.entity;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonValue;

public enum BudgetPeriodType {
    WEEKLY("weekly"), MONTHLY("monthly"), QUARTERLY("quarterly"), YEARLY("yearly"), CUSTOM("custom");
    private final String value;
    BudgetPeriodType(String value) { this.value = value; }
    @JsonValue public String value() { return value; }
    @JsonCreator
    public static BudgetPeriodType fromValue(String value) {
        for (BudgetPeriodType period : values()) if (period.value.equals(value)) return period;
        throw new IllegalArgumentException("Period type must be weekly, monthly, quarterly, yearly, or custom");
    }
}
