package com.personalfinance.features.investments.dto;

import com.personalfinance.features.investments.entity.InvestmentStatus;
import com.personalfinance.features.investments.entity.InvestmentType;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;

public record InvestmentResponse(
        String id, String name, InvestmentType type, String accountId,
        long investedMinor, long currentValueMinor, Long maturityAmountMinor,
        String currencyCode, BigDecimal expectedReturnRate, LocalDate startDate,
        LocalDate maturityDate, String frequency, String notes, InvestmentStatus status,
        long gainLossMinor, BigDecimal returnPercentage, Instant createdAt, Instant updatedAt
) { }
