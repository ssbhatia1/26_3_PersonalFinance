package com.personalfinance.features.loans.dto;

import java.math.BigInteger;

public record LoanRepaymentSummaryResponse(String loanId, String currencyCode, long originalPrincipalMinor,
                                          long outstandingPrincipalMinor, BigInteger totalPaymentMinor,
                                          BigInteger totalPrincipalRepaidMinor, BigInteger totalInterestPaidMinor,
                                          long repaymentCount) { }
