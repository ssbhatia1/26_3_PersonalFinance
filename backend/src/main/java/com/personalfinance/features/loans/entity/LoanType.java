package com.personalfinance.features.loans.entity;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonValue;

public enum LoanType {
    BORROWED("borrowed"), LENT("lent");
    private final String value;
    LoanType(String value) { this.value = value; }
    @JsonValue public String value() { return value; }
    @JsonCreator
    public static LoanType fromValue(String value) {
        for (LoanType type : values()) if (type.value.equals(value)) return type;
        throw new IllegalArgumentException("Loan type must be borrowed or lent");
    }
}
