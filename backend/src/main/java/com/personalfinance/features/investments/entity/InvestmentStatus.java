package com.personalfinance.features.investments.entity;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonValue;

public enum InvestmentStatus {
    ACTIVE("active"), MATURED("matured"), CLOSED("closed");
    private final String value;
    InvestmentStatus(String value) { this.value = value; }
    @JsonValue public String value() { return value; }
    @JsonCreator public static InvestmentStatus fromValue(String value) {
        for (InvestmentStatus status : values()) if (status.value.equals(value)) return status;
        throw new IllegalArgumentException("Investment status must be active, matured, or closed");
    }
}
