package com.personalfinance.features.financialgoals.dto;

import com.personalfinance.features.financialgoals.entity.GoalStatus;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;

public record FinancialGoalResponse(String id, String name, long targetMinor, long currentMinor,
                                    long remainingMinor, BigDecimal percentageCompleted,
                                    String currencyCode, LocalDate targetDate, String linkedAccountId,
                                    String icon, GoalStatus status, boolean completed,
                                    Instant createdAt, Instant updatedAt) { }
