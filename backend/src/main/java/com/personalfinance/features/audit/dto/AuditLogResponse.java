package com.personalfinance.features.audit.dto;

import java.time.Instant;

public record AuditLogResponse(
        String id,
        String actorDeviceId,
        String entityType,
        String entityId,
        String action,
        Instant occurredAtUtc
) {
}
