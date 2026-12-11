package com.personalfinance.features.loans.entity;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonValue;

public enum RepaymentStatus {
    COMPLETED("completed"), REVERSED("reversed");
    private final String value;
    RepaymentStatus(String value) { this.value = value; }
    @JsonValue public String value() { return value; }
    @JsonCreator public static RepaymentStatus fromValue(String value) {
        for (RepaymentStatus status : values()) if (status.value.equals(value)) return status;
        throw new IllegalArgumentException("Repayment status must be completed or reversed");
    }
}
