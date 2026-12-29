package com.personalfinance.features.support.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.PreUpdate;
import jakarta.persistence.Table;

import java.time.Instant;

@Entity
@Table(name = "support_requests")
public class SupportRequestEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;

    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;

    @Column(name = "subject", nullable = false, length = 160)
    private String subject;

    @Column(name = "category", nullable = false, length = 32)
    private String category;

    @Column(name = "description", nullable = false, length = 5000)
    private String description;

    @Column(name = "status", nullable = false, length = 32)
    private String status;

    @Column(name = "include_sanitized_diagnostics", nullable = false)
    private boolean includeSanitizedDiagnostics;

    @Column(name = "diagnostic_snapshot_json", columnDefinition = "TEXT")
    private String diagnosticSnapshotJson;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;

    protected SupportRequestEntity() { }

    public SupportRequestEntity(
            String id,
            String ownerId,
            String subject,
            String category,
            String description,
            String status,
            boolean includeSanitizedDiagnostics,
            String diagnosticSnapshotJson) {
        this.id = id;
        this.ownerId = ownerId;
        this.subject = subject;
        this.category = category;
        this.description = description;
        this.status = status;
        this.includeSanitizedDiagnostics = includeSanitizedDiagnostics;
        this.diagnosticSnapshotJson = diagnosticSnapshotJson;
    }

    public void updateStatus(String status) { this.status = status; }

    @PrePersist
    void beforeInsert() {
        Instant now = Instant.now();
        if (createdAt == null) createdAt = now;
        updatedAt = now;
    }

    @PreUpdate
    void beforeUpdate() { updatedAt = Instant.now(); }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getSubject() { return subject; }
    public String getCategory() { return category; }
    public String getDescription() { return description; }
    public String getStatus() { return status; }
    public boolean isIncludeSanitizedDiagnostics() { return includeSanitizedDiagnostics; }
    public String getDiagnosticSnapshotJson() { return diagnosticSnapshotJson; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getUpdatedAt() { return updatedAt; }
}
