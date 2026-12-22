package com.personalfinance.features.recurringtransactions.entity;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonValue;

public enum Frequency {
    ONCE("once"), DAILY("daily"), WEEKLY("weekly"), MONTHLY("monthly"),
    QUARTERLY("quarterly"), YEARLY("yearly"), CUSTOM("custom");

    private final String value;
    Frequency(String value) { this.value = value; }
    @JsonValue public String value() { return value; }

    @JsonCreator
    public static Frequency fromValue(String value) {
        for (Frequency frequency : values()) if (frequency.value.equals(value)) return frequency;
        throw new IllegalArgumentException("Frequency must be once, daily, weekly, monthly, quarterly, yearly, or custom");
    }
}
