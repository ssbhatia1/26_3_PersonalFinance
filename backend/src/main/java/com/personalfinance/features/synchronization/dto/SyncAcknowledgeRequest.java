package com.personalfinance.features.synchronization.dto;

import jakarta.validation.constraints.Min;

public record SyncAcknowledgeRequest(@Min(0) long cursor) { }
