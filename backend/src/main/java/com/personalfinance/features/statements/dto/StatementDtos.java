package com.personalfinance.features.statements.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

public final class StatementDtos {
    private StatementDtos() {}

    public record StageRow(
            @NotNull LocalDate transactionDate,
            @Size(max = 500) String description,
            @Size(max = 160) String referenceNumber,
            @NotNull @Positive Long amountMinor,
            @NotBlank @Size(max = 16) String direction,
            @NotBlank @Size(max = 3) String currencyCode,
            String rawRowJson
    ) {}

    public record StageBatchRequest(
            @NotBlank @Size(max = 128) String accountId,
            @NotBlank @Size(max = 255) String fileName,
            @NotBlank @Size(max = 32) String formatType,
            @NotBlank @Size(min = 64, max = 64) String sha256,
            @NotNull @Valid List<StageRow> rows
    ) {}

    public record ConfirmRequest(
            @NotNull @Size(min = 1, max = 500) List<String> stagingIds
    ) {}

    public record BatchResponse(
            String id, String accountId, String fileName, String formatType, String sha256,
            String status, int stagedCount, int duplicateCount, int reconciledCount,
            Instant createdAt, Instant updatedAt
    ) {}

    public record StagingResponse(
            String id, String batchId, LocalDate transactionDate, String description,
            String referenceNumber, long amountMinor, String direction, String currencyCode,
            String duplicateOfTransactionId, String reviewStatus, double confidence
    ) {}
}
