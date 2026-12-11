package com.personalfinance.features.categories.entity;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonValue;

public enum CategoryType {
    INCOME("income"), EXPENSE("expense"), TRANSFER("transfer");

    private final String value;

    CategoryType(String value) { this.value = value; }

    @JsonValue
    public String value() { return value; }

    @JsonCreator
    public static CategoryType fromValue(String value) {
        for (CategoryType type : values()) {
            if (type.value.equals(value)) return type;
        }
        throw new IllegalArgumentException("Type must be income, expense, or transfer");
    }
}
