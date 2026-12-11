package com.personalfinance.features.loans.dto;

import com.personalfinance.features.loans.entity.RepaymentStatus;

import java.time.Instant;
import java.time.LocalDate;

public record LoanRepaymentResponse(String id, String loanId, String accountId, String transactionId,
                                    long paymentMinor, long principalMinor, long interestMinor,
                                    String currencyCode, LocalDate paymentDate, String notes,
                                    RepaymentStatus status, Instant createdAt) { }
