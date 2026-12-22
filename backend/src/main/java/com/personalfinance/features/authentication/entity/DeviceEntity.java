package com.personalfinance.features.authentication.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import java.time.Instant;

@Entity
@Table(name = "devices")
public class DeviceEntity {

    @Id
    @Column(name = "id", length = 128)
    private String id;

    @Column(name = "owner_id", nullable = false, length = 128)
    private String ownerId;

    @Column(name = "platform", nullable = false, length = 16)
    private String platform;

    @Column(name = "display_name", length = 120)
    private String displayName;

    @Column(name = "created_at", nullable = false, insertable = false, updatable = false)
    private Instant createdAt;

    @Column(name = "last_seen_at")
    private Instant lastSeenAt;

    @Column(name = "revoked_at")
    private Instant revokedAt;

    @Column(name = "last_pulled_revision", nullable = false, insertable = false)
    private long lastPulledRevision;

    protected DeviceEntity() {
    }

    public DeviceEntity(String id, String ownerId, String platform, String displayName) {
        this.id = id;
        this.ownerId = ownerId;
        this.platform = platform;
        this.displayName = displayName;
        this.lastSeenAt = Instant.now();
    }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getPlatform() { return platform; }
    public String getDisplayName() { return displayName; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getLastSeenAt() { return lastSeenAt; }
    public Instant getRevokedAt() { return revokedAt; }
    public long getLastPulledRevision() { return lastPulledRevision; }

    public void updateLastSeen() { this.lastSeenAt = Instant.now(); }
    public void revoke() { this.revokedAt = Instant.now(); }
}
