package com.personalfinance.features.attachments.dto;

import java.time.Instant;

public record AttachmentResponse(
        String id,
        String transactionId,
        String accountId,
        String fileName,
        String contentType,
        long fileSize,
        String checksumSha256,
        Instant uploadedAt) {
}
