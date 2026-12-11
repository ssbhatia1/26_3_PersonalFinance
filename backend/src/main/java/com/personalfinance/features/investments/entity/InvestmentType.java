package com.personalfinance.features.investments.entity;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonValue;

public enum InvestmentType {
    FIXED_DEPOSIT("fd"), RECURRING_DEPOSIT("rd"), MUTUAL_FUND("mutual_fund"), STOCK("stock"),
    ETF("etf"), BOND("bond"), GOLD("gold"), REAL_ESTATE("real_estate"),
    CRYPTOCURRENCY("cryptocurrency"), OTHER("other");

    private final String value;
    InvestmentType(String value) { this.value = value; }
    @JsonValue public String value() { return value; }

    @JsonCreator
    public static InvestmentType fromValue(String value) {
        if (value != null) {
            String normalized = value.trim().toLowerCase().replace('-', '_').replace(' ', '_');
            if (normalized.equals("fixed_deposit")) normalized = "fd";
            if (normalized.equals("recurring_deposit")) normalized = "rd";
            if (normalized.equals("stocks")) normalized = "stock";
            if (normalized.equals("mutual_funds")) normalized = "mutual_fund";
            if (normalized.equals("exchange_traded_fund") || normalized.equals("exchange_traded_funds")) {
                normalized = "etf";
            }
            if (normalized.equals("crypto") || normalized.equals("cryptocurrency")) normalized = "cryptocurrency";
            for (InvestmentType type : values()) if (type.value.equals(normalized)) return type;
        }
        throw new IllegalArgumentException("Investment type must be fd, rd, mutual_fund, stock, etf, bond, gold, real_estate, cryptocurrency, or other");
    }
}
