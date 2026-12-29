package com.personalfinance.features.receiptocr.dto;

import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

public final class ReceiptOcrDtos {
    private ReceiptOcrDtos() { }

    public record LineItemDto(
            String description,
            Double quantity,
            Long unitPriceMinor,
            Long lineTotalMinor
    ) { }

    public record RegisterFromAttachmentRequest(
            @NotBlank @Size(max = 128) String attachmentId,
            @Size(max = 128) String accountId,
            @Size(max = 160) String idempotencyKey
    ) { }

    public record ReviewReceiptOcrRequest(
            @Size(max = 128) String accountId,
            @Size(max = 200) String merchantName,
            @Size(max = 64) String receiptDateTime,
            @Pattern(regexp = "^[A-Z]{3}$", message = "Currency code must be a 3-letter ISO code")
            String currencyCode,
            @Min(0) Long totalAmountMinor,
            @Min(0) Long subtotalAmountMinor,
            @Min(0) Long taxAmountMinor,
            @Min(0) Long discountAmountMinor,
            @Size(max = 80) String paymentMethod,
            String lineItemsJson,
            boolean reject
    ) { }

    public record ConfirmReceiptOcrRequest(
            @NotBlank @Size(max = 128) String accountId,
            @Size(max = 128) String categoryId,
            @NotNull @Positive Long amountMinor,
            @NotBlank @Pattern(regexp = "^[A-Z]{3}$") String currencyCode,
            @NotNull LocalDate localDate,
            @NotBlank @Size(max = 64) String timezoneId,
            @Size(max = 200) String merchantName,
            @Size(max = 80) String paymentMethod,
            @Size(max = 500) String description,
            @Size(max = 1000) String notes
    ) { }

    public record ReceiptOcrProviderStatusResponse(
            String providerName,
            boolean configured,
            String status,
            List<String> supportedContentTypes,
            long maxFileSizeBytes,
            String message
    ) { }

    public record ReceiptOcrRecordResponse(
            String id,
            String attachmentId,
            String accountId,
            String confirmedTransactionId,
            String providerName,
            String ocrStatus,
            String reviewStatus,
            String rawOcrText,
            String rawProviderPayloadJson,
            String merchantName,
            String receiptDateTime,
            String currencyCode,
            Long totalAmountMinor,
            Long subtotalAmountMinor,
            Long taxAmountMinor,
            Long discountAmountMinor,
            String paymentMethod,
            String lineItemsJson,
            String fieldConfidenceJson,
            String warningsJson,
            String errorCode,
            String errorMessage,
            int retryCount,
            Instant createdAt,
            Instant updatedAt,
            Instant processedAt,
            Instant confirmedAt
    ) { }
}
