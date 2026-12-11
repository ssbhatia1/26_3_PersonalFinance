package com.personalfinance.features.investments.dto;

import com.personalfinance.features.investments.entity.InvestmentStatus;
import com.personalfinance.features.investments.entity.InvestmentType;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import java.math.BigDecimal;
import java.time.LocalDate;

public record UpdateInvestmentRequest(
        @NotBlank @Size(max = 160) String name,
        @NotNull InvestmentType type,
        @Size(max = 128) String accountId,
        @NotNull @PositiveOrZero Long investedMinor,
        @NotNull @PositiveOrZero Long currentValueMinor,
        @PositiveOrZero Long maturityAmountMinor,
        @DecimalMin("0.0") @Digits(integer = 3, fraction = 6) BigDecimal expectedReturnRate,
        @NotNull LocalDate startDate,
        LocalDate maturityDate,
        @Size(max = 24) String frequency,
        @Size(max = 20_000) String notes,
        @NotNull InvestmentStatus status
) { }
