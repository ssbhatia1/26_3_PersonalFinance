package com.personalfinance.features.networth.dto;

import java.time.Instant;
import java.util.List;

public final class NetWorthDtos {
    private NetWorthDtos() {
    }

    public record CurrencyNetWorthBreakdown(
            String currencyCode,
            long liquidCashAndBankMinor,
            long investmentAssetsMinor,
            long lentReceivablesMinor,
            long totalAssetsMinor,
            long creditCardLiabilitiesMinor,
            long borrowedLoansMinor,
            long totalLiabilitiesMinor,
            long netWorthMinor
    ) {
    }

    public record NetWorthSummaryResponse(
            Instant calculatedAtUtc,
            List<CurrencyNetWorthBreakdown> currencies,
            List<String> formulaNotes
    ) {
    }
}
