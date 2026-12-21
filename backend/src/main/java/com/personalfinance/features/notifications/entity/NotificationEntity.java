package com.personalfinance.features.notifications.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import java.time.Instant;

@Entity
@Table(name = "notifications")
public class NotificationEntity {
    @Id
    @Column(length = 128)
    private String id;

    @Column(name = "owner_id", nullable = false, length = 128)
    private String ownerId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 32)
    private NotificationType type;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 16)
    private NotificationStatus status = NotificationStatus.UNREAD;

    @Column(nullable = false, length = 200)
    private String title;

    @Column(nullable = false, length = 1000)
    private String body;

    @Column(name = "source_event_id", length = 180)
    private String sourceEventId;

    @Column(name = "occurred_at_utc", nullable = false)
    private Instant occurredAtUtc;

    @Column(name = "read_at")
    private Instant readAt;

    @Column(name = "created_at", nullable = false, insertable = false, updatable = false)
    private Instant createdAt;

    protected NotificationEntity() { }

    public NotificationEntity(String id, String ownerId, NotificationType type, String title, String body,
                               String sourceEventId, Instant occurredAtUtc) {
        this.id = id;
        this.ownerId = ownerId;
        this.type = type;
        this.title = title;
        this.body = body;
        this.sourceEventId = sourceEventId;
        this.occurredAtUtc = occurredAtUtc;
    }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public NotificationType getType() { return type; }
    public NotificationStatus getStatus() { return status; }
    public String getTitle() { return title; }
    public String getBody() { return body; }
    public String getSourceEventId() { return sourceEventId; }
    public Instant getOccurredAtUtc() { return occurredAtUtc; }
    public Instant getReadAt() { return readAt; }
    public Instant getCreatedAt() { return createdAt; }

    public void markRead(Instant at) {
        this.status = NotificationStatus.READ;
        this.readAt = at;
    }

    public void dismiss() { this.status = NotificationStatus.DISMISSED; }
}
