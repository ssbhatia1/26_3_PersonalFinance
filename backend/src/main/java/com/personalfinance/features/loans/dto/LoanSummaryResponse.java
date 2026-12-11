package com.personalfinance.features.loans.dto;

import com.personalfinance.features.loans.entity.LoanStatus;
import com.personalfinance.features.loans.entity.LoanType;

import java.math.BigInteger;

public record LoanSummaryResponse(
        String loanId, LoanType loanType, LoanStatus status, String currencyCode,
        long originalPrincipalMinor, long outstandingPrincipalMinor,
        BigInteger totalRepaidMinor, BigInteger principalRepaidMinor, BigInteger interestPaidMinor
) { }
