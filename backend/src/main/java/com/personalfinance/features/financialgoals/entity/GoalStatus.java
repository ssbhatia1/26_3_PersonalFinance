package com.personalfinance.features.financialgoals.entity;

import com.fasterxml.jackson.annotation.JsonValue;

public enum GoalStatus {
    ACTIVE("active"), COMPLETED("completed"), OVERDUE("overdue");
    private final String value;
    GoalStatus(String value) { this.value = value; }
    @JsonValue public String value() { return value; }
}
