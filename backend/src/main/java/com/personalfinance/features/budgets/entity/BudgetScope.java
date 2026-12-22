package com.personalfinance.features.budgets.entity;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonValue;

public enum BudgetScope {
    CATEGORY("category"), ACCOUNT("account"), OVERALL("overall");
    private final String value;
    BudgetScope(String value) { this.value = value; }
    @JsonValue public String value() { return value; }
    @JsonCreator
    public static BudgetScope fromValue(String value) {
        for (BudgetScope scope : values()) if (scope.value.equals(value)) return scope;
        throw new IllegalArgumentException("Scope must be category, account, or overall");
    }
}
