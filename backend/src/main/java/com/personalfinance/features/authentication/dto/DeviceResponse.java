package com.personalfinance.features.authentication.dto;

import java.time.Instant;

public record DeviceResponse(
        String id,
        String platform,
        String displayName,
        Instant createdAt,
        Instant lastSeenAt,
        Instant revokedAt,
        long lastPulledRevision
) {
}
