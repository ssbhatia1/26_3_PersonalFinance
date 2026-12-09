package com.personalfinance.features.audit.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

import java.time.Instant;

@Entity
@Table(name = "audit_logs")
public class AuditLogEntity {
    @Id
    @Column(name = "id", length = 128)
    private String id;

    @Column(name = "owner_id", nullable = false, length = 128)
    private String ownerId;

    @Column(name = "actor_device_id", length = 128)
    private String actorDeviceId;

    @Column(name = "entity_type", nullable = false, length = 48)
    private String entityType;

    @Column(name = "entity_id", nullable = false, length = 128)
    private String entityId;

    @Column(name = "action", nullable = false, length = 24)
    private String action;

    @JdbcTypeCode(SqlTypes.JSON)
    @Column(name = "previous_value", columnDefinition = "jsonb")
    private String previousValue;

    @JdbcTypeCode(SqlTypes.JSON)
    @Column(name = "new_value", columnDefinition = "jsonb")
    private String newValue;

    @Column(name = "occurred_at_utc", nullable = false, insertable = false, updatable = false)
    private Instant occurredAtUtc;

    @Column(name = "correlation_id", length = 128)
    private String correlationId;

    @Column(name = "entity_revision")
    private Long entityRevision;

    protected AuditLogEntity() {
    }

    public AuditLogEntity(
            String id, String ownerId, String actorDeviceId, String entityType,
            String entityId, String action, String correlationId) {
        this.id = id;
        this.ownerId = ownerId;
        this.actorDeviceId = actorDeviceId;
        this.entityType = entityType;
        this.entityId = entityId;
        this.action = action;
        this.correlationId = correlationId;
    }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getActorDeviceId() { return actorDeviceId; }
    public String getEntityType() { return entityType; }
    public String getEntityId() { return entityId; }
    public String getAction() { return action; }
    public Instant getOccurredAtUtc() { return occurredAtUtc; }
}
