package com.personalfinance.features.backup.dto;

import java.time.Instant;

public final class CloudBackupDtos {
    private CloudBackupDtos() { }

    public record CloudBackupProviderStatusResponse(
            String providerName,
            boolean configured,
            String status,
            long maxBackupBytes,
            long quotaBytesPerUser,
            int retentionDays,
            String message
    ) { }

    public record CloudBackupRecordResponse(
            String id,
            String providerName,
            String objectKey,
            int formatVersion,
            String cipherSuite,
            int schemaVersion,
            String ciphertextSha256,
            long byteSize,
            String uploadStatus,
            Instant retentionExpiresAt,
            String errorCode,
            String errorMessage,
            Instant createdAt,
            Instant updatedAt
    ) { }
}
