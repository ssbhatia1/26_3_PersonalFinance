package com.personalfinance.features.transactions.entity;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonValue;

public enum TransactionStatus {
    COMPLETED("completed"), PENDING("pending"), FAILED("failed"), CANCELLED("cancelled"), REVERSED("reversed");
    private final String value;
    TransactionStatus(String value) { this.value = value; }
    @JsonValue public String value() { return value; }
    @JsonCreator
    public static TransactionStatus fromValue(String value) {
        for (TransactionStatus status : values()) if (status.value.equals(value)) return status;
        throw new IllegalArgumentException("Status must be completed, pending, failed, cancelled, or reversed");
    }
}
