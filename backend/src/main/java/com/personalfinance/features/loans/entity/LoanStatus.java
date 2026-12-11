package com.personalfinance.features.loans.entity;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonValue;

public enum LoanStatus {
    ACTIVE("active"), CLOSED("closed"), DEFAULTED("defaulted");
    private final String value;
    LoanStatus(String value) { this.value = value; }
    @JsonValue public String value() { return value; }
    @JsonCreator
    public static LoanStatus fromValue(String value) {
        for (LoanStatus status : values()) if (status.value.equals(value)) return status;
        throw new IllegalArgumentException("Loan status must be active, closed, or defaulted");
    }
}
