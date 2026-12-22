package com.personalfinance.features.dashboard.dto;

import java.math.BigInteger;
import java.util.List;

public record AccountSummaryResponse(long accountCount, long activeAccountCount,
                                     List<AccountBalance> accounts, List<CurrencyBalance> balancesByCurrency) {
    public record AccountBalance(String id, String name, String type, String status,
                                 String currencyCode, long currentBalanceMinor) { }
    public record CurrencyBalance(String currencyCode, BigInteger balanceMinor) { }
}
