package com.personalfinance.features.recurringtransactions.entity;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonValue;

public enum RecurringType {
    INCOME("income"), EXPENSE("expense"), TRANSFER("transfer");
    private final String value;
    RecurringType(String value) { this.value = value; }
    @JsonValue public String value() { return value; }
    @JsonCreator
    public static RecurringType fromValue(String value) {
        for (RecurringType type : values()) if (type.value.equals(value)) return type;
        throw new IllegalArgumentException("Type must be income, expense, or transfer");
    }
}
