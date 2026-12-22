package com.personalfinance.features.recurringtransactions.dto;

import jakarta.validation.constraints.Positive;

public record ExecuteRecurringRequest(@Positive Long amountMinor) { }
