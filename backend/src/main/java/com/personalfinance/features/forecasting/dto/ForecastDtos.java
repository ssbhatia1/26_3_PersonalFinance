package com.personalfinance.features.forecasting.dto;

import java.time.LocalDate;
import java.util.List;

public final class ForecastDtos {
    private ForecastDtos() {}

    public record RunwayForecast(
            String currencyCode,
            long averageMonthlyOutflowMinor,
            long averageMonthlyInflowMinor,
            long currentBalanceMinor,
            int projectedRunwayDays,
            double uncertaintyPercent,
            String model,
            String assumption,
            boolean sufficientHistory,
            LocalDate asOfDate
    ) {}

    public record CashFlowProjection(
            List<RunwayForecast> currencies
    ) {}
}
