package com.personalfinance.common.money;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.Currency;
import java.util.Locale;
import java.util.Set;
import java.util.stream.Collectors;

/**
 * Canonical ISO 4217 money contract for backend financial services.
 * Enforces currency-specific minor-unit exponents (0, 2, or 3 decimals),
 * deterministic HALF_UP rounding, and overflow-safe arithmetic.
 */
public final class CurrencyMoney {
    private static final Set<String> VALID_ISO_CODES = Currency.getAvailableCurrencies()
            .stream()
            .map(Currency::getCurrencyCode)
            .collect(Collectors.toUnmodifiableSet());

    private CurrencyMoney() {
    }

    public static String normalizeAndValidate(String code, String fieldName) {
        if (code == null || code.trim().length() != 3) {
            throw new IllegalArgumentException(fieldName + " must be a 3-letter ISO 4217 code");
        }
        String normalized = code.trim().toUpperCase(Locale.ROOT);
        if (!VALID_ISO_CODES.contains(normalized)) {
            throw new IllegalArgumentException("Unsupported ISO currency code for " + fieldName + ": " + normalized);
        }
        return normalized;
    }

    public static int fractionDigits(String currencyCode) {
        String normalized = normalizeAndValidate(currencyCode, "currencyCode");
        int digits = Currency.getInstance(normalized).getDefaultFractionDigits();
        return digits < 0 ? 2 : digits;
    }

    public static BigDecimal roundMajor(BigDecimal majorAmount, String currencyCode) {
        if (majorAmount == null) {
            throw new IllegalArgumentException("amount must not be null");
        }
        return majorAmount.setScale(fractionDigits(currencyCode), RoundingMode.HALF_UP);
    }

    public static long toMinorUnits(BigDecimal majorAmount, String currencyCode) {
        int digits = fractionDigits(currencyCode);
        BigDecimal rounded = majorAmount.setScale(digits, RoundingMode.HALF_UP);
        try {
            return rounded.movePointRight(digits).longValueExact();
        } catch (ArithmeticException ex) {
            throw new IllegalArgumentException("Monetary amount overflows minor-unit range for " + currencyCode, ex);
        }
    }

    public static BigDecimal fromMinorUnits(long minorUnits, String currencyCode) {
        int digits = fractionDigits(currencyCode);
        return BigDecimal.valueOf(minorUnits).movePointLeft(digits);
    }

    public static long addMinorExact(long a, long b) {
        return Math.addExact(a, b);
    }

    public static long subtractMinorExact(long a, long b) {
        return Math.subtractExact(a, b);
    }
}
