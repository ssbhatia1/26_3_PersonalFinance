package com.personalfinance.features.transactions.entity;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonValue;

public enum TransactionType {
    INCOME("income"), EXPENSE("expense"), TRANSFER("transfer"),
    REFUND("refund"), REVERSAL("reversal"), ADJUSTMENT("adjustment");

    private final String value;

    TransactionType(String value) { this.value = value; }

    @JsonValue
    public String value() { return value; }

    @JsonCreator
    public static TransactionType fromValue(String value) {
        for (TransactionType type : values()) {
            if (type.value.equals(value)) return type;
        }
        throw new IllegalArgumentException("Type must be income, expense, transfer, refund, reversal, or adjustment");
    }
}
