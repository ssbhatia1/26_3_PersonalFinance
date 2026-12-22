package com.personalfinance.features.synchronization.dto;

import com.fasterxml.jackson.databind.JsonNode;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;

public record SyncOperation(
        @NotBlank String idempotencyKey,
        @NotBlank String entityType,
        @NotBlank String entityId,
        @NotBlank String operation,
        @Min(0) long baseRevision,
        @Min(1) int payloadVersion,
        @NotNull JsonNode payload) { }
