package com.personalfinance.features.accounts.dto;

import com.personalfinance.features.accounts.entity.AccountStatus;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import java.math.BigDecimal;
import java.time.LocalDate;

/** Partial update request for account metadata; omitted (null) fields retain their existing values. */
public record PatchAccountRequest(
        @Size(max = 160) String name,
        @Size(max = 48) String type,
        @Size(max = 160) String institution,
        @Size(max = 80) String maskedReference,
        AccountStatus status,
        @PositiveOrZero Long creditLimitMinor,
        @DecimalMin("0.000000") @Digits(integer = 3, fraction = 6) BigDecimal interestRate,
        LocalDate openedAt,
        String notes
) {
}
