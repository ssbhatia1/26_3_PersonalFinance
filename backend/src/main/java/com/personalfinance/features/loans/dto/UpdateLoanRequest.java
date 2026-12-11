package com.personalfinance.features.loans.dto;

import com.personalfinance.features.loans.entity.LoanStatus;
import com.personalfinance.features.loans.entity.LoanType;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import java.math.BigDecimal;
import java.time.LocalDate;

public record UpdateLoanRequest(
        @NotBlank @Size(max = 200) String borrowerLenderName,
        @NotNull LoanType loanType,
        @NotNull @DecimalMin("0.000000") @Digits(integer = 3, fraction = 6) BigDecimal interestRate,
        @NotNull Boolean flexibleInterest,
        @NotNull @Positive Integer termMonths,
        @NotNull @PositiveOrZero Long emiAmountMinor,
        @NotNull LocalDate startDate,
        @NotNull LoanStatus status
) { }
