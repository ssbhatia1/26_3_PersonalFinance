package com.personalfinance.features.loans.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import java.time.LocalDate;

public record UpdateLoanRepaymentRequest(
        @NotBlank @Size(max = 128) String accountId,
        @PositiveOrZero long principalMinor,
        @PositiveOrZero long interestMinor,
        @NotNull LocalDate paymentDate,
        @Size(max = 20_000) String notes
) { }
