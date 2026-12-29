package com.personalfinance.features.currencies.dto;

import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

import java.math.BigDecimal;
import java.time.Instant;

public final class MultiCurrencyDtos {
    private MultiCurrencyDtos() {
    }

    public record UpsertExchangeRateRequest(
            @NotBlank @Size(min = 3, max = 3) String baseCurrency,
            @NotBlank @Size(min = 3, max = 3) String quoteCurrency,
            @NotNull @DecimalMin(value = "0.00000001") BigDecimal rate,
            @NotBlank @Size(max = 120) String source,
            Instant effectiveAtUtc
    ) {
    }

    public record ExchangeRateResponse(
            String id,
            String baseCurrency,
            String quoteCurrency,
            BigDecimal rate,
            String source,
            Instant effectiveAtUtc,
            boolean stale,
            Instant createdAt,
            Instant updatedAt
    ) {
    }

    public record ConvertAmountRequest(
            @NotNull @DecimalMin(value = "0.0") BigDecimal amount,
            @NotBlank @Size(min = 3, max = 3) String fromCurrency,
            @NotBlank @Size(min = 3, max = 3) String toCurrency,
            Boolean allowStaleRate
    ) {
    }

    public record ConvertedAmountResponse(
            BigDecimal originalAmount,
            String originalCurrency,
            long originalMinorUnits,
            BigDecimal convertedAmount,
            String targetCurrency,
            long convertedMinorUnits,
            BigDecimal rate,
            String source,
            Instant effectiveAtUtc,
            boolean stale
    ) {
    }
}
