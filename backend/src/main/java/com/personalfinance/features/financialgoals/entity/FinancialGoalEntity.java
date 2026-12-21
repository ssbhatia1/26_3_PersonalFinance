package com.personalfinance.features.financialgoals.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.PreUpdate;
import jakarta.persistence.Table;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

import java.time.Instant;
import java.time.LocalDate;

@Entity
@Table(name = "financial_goals")
public class FinancialGoalEntity {
    @Id @Column(name = "id", nullable = false, length = 128)
    private String id;
    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;
    @Column(name = "name", nullable = false, length = 160)
    private String name;
    @Column(name = "target_minor", nullable = false)
    private long targetMinor;
    @Column(name = "current_minor", nullable = false)
    private long currentMinor;
    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "currency_code", nullable = false, length = 3, columnDefinition = "char(3)")
    private String currencyCode;
    @Column(name = "target_date", nullable = false)
    private LocalDate targetDate;
    @Column(name = "linked_account_id", length = 128)
    private String linkedAccountId;
    @Column(name = "icon", nullable = false, length = 80)
    private String icon;
    @Column(name = "is_completed", nullable = false)
    private boolean completed;
    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;
    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;
    @Column(name = "deleted_at")
    private Instant deletedAt;
    @Column(name = "server_revision", nullable = false)
    private long serverRevision;

    protected FinancialGoalEntity() { }

    public FinancialGoalEntity(String id, String ownerId, String name, long targetMinor, long currentMinor,
                               String currencyCode, LocalDate targetDate, String linkedAccountId, String icon) {
        this.id = id;
        this.ownerId = ownerId;
        this.name = name;
        this.targetMinor = targetMinor;
        this.currentMinor = currentMinor;
        this.currencyCode = currencyCode;
        this.targetDate = targetDate;
        this.linkedAccountId = linkedAccountId;
        this.icon = icon;
        this.completed = currentMinor == targetMinor;
    }

    public void update(String name, long targetMinor, long currentMinor, String currencyCode,
                       LocalDate targetDate, String linkedAccountId, String icon) {
        this.name = name;
        this.targetMinor = targetMinor;
        this.currentMinor = currentMinor;
        this.currencyCode = currencyCode;
        this.targetDate = targetDate;
        this.linkedAccountId = linkedAccountId;
        this.icon = icon;
        this.completed = currentMinor == targetMinor;
    }

    public void softDelete(Instant at) { this.deletedAt = at; }
    @PrePersist void beforeInsert() { Instant now = Instant.now(); if (createdAt == null) createdAt = now; updatedAt = now; }
    @PreUpdate void beforeUpdate() { updatedAt = Instant.now(); }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getName() { return name; }
    public long getTargetMinor() { return targetMinor; }
    public long getCurrentMinor() { return currentMinor; }
    public String getCurrencyCode() { return currencyCode; }
    public LocalDate getTargetDate() { return targetDate; }
    public String getLinkedAccountId() { return linkedAccountId; }
    public String getIcon() { return icon; }
    public boolean isCompleted() { return completed; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getUpdatedAt() { return updatedAt; }
    public Instant getDeletedAt() { return deletedAt; }
    public long getServerRevision() { return serverRevision; }
}
