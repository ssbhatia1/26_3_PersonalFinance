package com.personalfinance.features.dashboard.dto;

import java.math.BigInteger;
import java.util.List;

public record LoanSummaryResponse(long loanCount, List<CurrencyLoanSummary> byCurrency) {
    public record CurrencyLoanSummary(String currencyCode, long borrowedLoanCount, long lentLoanCount,
                                      BigInteger borrowedOutstandingMinor, BigInteger lentOutstandingMinor,
                                      BigInteger principalRepaidMinor) { }
}
