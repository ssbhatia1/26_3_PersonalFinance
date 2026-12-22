package com.personalfinance.features.loans.dto;

import com.personalfinance.features.loans.entity.LoanStatus;
import com.personalfinance.features.loans.entity.LoanType;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;

public record LoanResponse(
        String id, String accountId, String borrowerLenderName, LoanType loanType,
        long principalMinor, long outstandingMinor, String currencyCode,
        BigDecimal interestRate, boolean flexibleInterest, int termMonths,
        long emiAmountMinor, LocalDate startDate, LocalDate maturityDate,
        LoanStatus status, Instant createdAt, Instant updatedAt
) { }
