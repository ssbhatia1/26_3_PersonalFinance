package com.personalfinance.features.investments.dto;

import java.math.BigDecimal;
import java.math.BigInteger;
import java.util.List;

public record InvestmentSummaryResponse(long investmentCount, long activeCount,
                                       List<CurrencyPortfolioSummary> byCurrency) {
    public record CurrencyPortfolioSummary(String currencyCode, BigInteger investedMinor,
                                           BigInteger currentValueMinor, BigInteger gainLossMinor,
                                           BigDecimal returnPercentage) { }
}
