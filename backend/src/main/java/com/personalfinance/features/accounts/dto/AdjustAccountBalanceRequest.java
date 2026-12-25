package com.personalfinance.features.accounts.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

import java.time.Instant;
import java.time.LocalDate;

public record AdjustAccountBalanceRequest(
        @NotNull Long targetBalanceMinor,
        @NotBlank @Size(max = 1000) String reason,
        Instant occurredAtUtc,
        LocalDate localDate,
        @Size(max = 64) String timezoneId,
        @Size(max = 16) String adjustmentType
) {
}
