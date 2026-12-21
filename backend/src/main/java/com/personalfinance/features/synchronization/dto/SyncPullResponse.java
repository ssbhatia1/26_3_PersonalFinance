package com.personalfinance.features.synchronization.dto;

import com.fasterxml.jackson.databind.JsonNode;
import java.time.Instant;
import java.util.List;

public record SyncPullResponse(List<Change> changes, long nextCursor, boolean hasMore) {
    public record Change(long serverRevision, String entityType, String entityId, String operation,
                         int payloadVersion, JsonNode payload, Instant occurredAtUtc) { }
}
