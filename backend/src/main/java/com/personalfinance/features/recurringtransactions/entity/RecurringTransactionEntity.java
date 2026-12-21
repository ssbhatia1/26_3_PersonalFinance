package com.personalfinance.features.recurringtransactions.entity;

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
@Table(name = "recurring_transactions")
public class RecurringTransactionEntity {
    @Id @Column(name = "id", nullable = false, length = 128)
    private String id;
    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;
    @Column(name = "title", nullable = false, length = 200)
    private String title;
    @Column(name = "source_account_id", nullable = false, length = 128)
    private String sourceAccountId;
    @Column(name = "destination_account_id", length = 128)
    private String destinationAccountId;
    @Column(name = "category_id", length = 128)
    private String categoryId;
    @Column(name = "type", nullable = false, length = 16)
    private String type;
    @Column(name = "amount_minor", nullable = false)
    private long amountMinor;
    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "currency_code", nullable = false, length = 3, columnDefinition = "char(3)")
    private String currencyCode;
    @Column(name = "frequency", nullable = false, length = 24)
    private String frequency;
    @Column(name = "interval_count", nullable = false)
    private int intervalCount;
    @Column(name = "interval_unit", nullable = false, length = 16)
    private String intervalUnit;
    @Column(name = "start_date", nullable = false)
    private LocalDate startDate;
    @Column(name = "end_date")
    private LocalDate endDate;
    @Column(name = "next_execution_date", nullable = false)
    private LocalDate nextExecutionDate;
    @Column(name = "last_executed_at")
    private Instant lastExecutedAt;
    @Column(name = "is_flexible_amount", nullable = false)
    private boolean flexibleAmount;
    @Column(name = "is_active", nullable = false)
    private boolean active;
    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;
    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;
    @Column(name = "deleted_at")
    private Instant deletedAt;
    @Column(name = "server_revision", nullable = false)
    private long serverRevision;

    protected RecurringTransactionEntity() { }

    public RecurringTransactionEntity(String id, String ownerId, String title, String sourceAccountId,
            String destinationAccountId, String categoryId, RecurringType type, long amountMinor,
            String currencyCode, Frequency frequency, int intervalCount, String intervalUnit,
            LocalDate startDate, LocalDate endDate, LocalDate nextExecutionDate, boolean flexibleAmount) {
        this.id = id;
        this.ownerId = ownerId;
        this.title = title;
        this.sourceAccountId = sourceAccountId;
        this.destinationAccountId = destinationAccountId;
        this.categoryId = categoryId;
        this.type = type.value();
        this.amountMinor = amountMinor;
        this.currencyCode = currencyCode;
        this.frequency = frequency.value();
        this.intervalCount = intervalCount;
        this.intervalUnit = intervalUnit;
        this.startDate = startDate;
        this.endDate = endDate;
        this.nextExecutionDate = nextExecutionDate;
        this.flexibleAmount = flexibleAmount;
        this.active = true;
    }

    public void update(String title, String sourceAccountId, String destinationAccountId, String categoryId,
            RecurringType type, long amountMinor, String currencyCode, Frequency frequency,
            int intervalCount, String intervalUnit, LocalDate startDate, LocalDate endDate,
            LocalDate nextExecutionDate, boolean flexibleAmount) {
        this.title = title;
        this.sourceAccountId = sourceAccountId;
        this.destinationAccountId = destinationAccountId;
        this.categoryId = categoryId;
        this.type = type.value();
        this.amountMinor = amountMinor;
        this.currencyCode = currencyCode;
        this.frequency = frequency.value();
        this.intervalCount = intervalCount;
        this.intervalUnit = intervalUnit;
        this.startDate = startDate;
        this.endDate = endDate;
        this.nextExecutionDate = nextExecutionDate;
        this.flexibleAmount = flexibleAmount;
    }

    public void setActive(boolean active) { this.active = active; }
    public void softDelete(Instant at) { this.deletedAt = at; this.active = false; }
    public void recordExecution(Instant at, LocalDate nextDate, boolean remainsActive) {
        this.lastExecutedAt = at;
        this.nextExecutionDate = nextDate;
        this.active = remainsActive;
    }
    public void deactivate() { this.active = false; }

    @PrePersist void beforeInsert() { Instant now = Instant.now(); if (createdAt == null) createdAt = now; updatedAt = now; }
    @PreUpdate void beforeUpdate() { updatedAt = Instant.now(); }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getTitle() { return title; }
    public String getSourceAccountId() { return sourceAccountId; }
    public String getDestinationAccountId() { return destinationAccountId; }
    public String getCategoryId() { return categoryId; }
    public RecurringType getType() { return RecurringType.fromValue(type); }
    public long getAmountMinor() { return amountMinor; }
    public String getCurrencyCode() { return currencyCode; }
    public Frequency getFrequency() { return Frequency.fromValue(frequency); }
    public int getIntervalCount() { return intervalCount; }
    public String getIntervalUnit() { return intervalUnit; }
    public LocalDate getStartDate() { return startDate; }
    public LocalDate getEndDate() { return endDate; }
    public LocalDate getNextExecutionDate() { return nextExecutionDate; }
    public Instant getLastExecutedAt() { return lastExecutedAt; }
    public boolean isFlexibleAmount() { return flexibleAmount; }
    public boolean isActive() { return active; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getUpdatedAt() { return updatedAt; }
    public Instant getDeletedAt() { return deletedAt; }
    public long getServerRevision() { return serverRevision; }
}
