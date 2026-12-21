package com.personalfinance.features.transactions.entity;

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
@Table(name = "transactions")
public class TransactionEntity {
    @Id @Column(name = "id", nullable = false, length = 128)
    private String id;
    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;
    @Column(name = "source_account_id", nullable = false, length = 128)
    private String sourceAccountId;
    @Column(name = "destination_account_id", length = 128)
    private String destinationAccountId;
    @Column(name = "category_id", length = 128)
    private String categoryId;
    @Column(name = "recurring_transaction_id", length = 128)
    private String recurringTransactionId;
    @Column(name = "type", nullable = false, length = 16)
    private String type;
    @Column(name = "amount_minor", nullable = false)
    private long amountMinor;
    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "currency_code", nullable = false, length = 3, columnDefinition = "char(3)")
    private String currencyCode;
    @Column(name = "occurred_at_utc", nullable = false)
    private Instant occurredAtUtc;
    @Column(name = "local_date", nullable = false)
    private LocalDate localDate;
    @Column(name = "timezone_id", nullable = false, length = 64)
    private String timezoneId;
    @Column(name = "description", columnDefinition = "text")
    private String description;
    @Column(name = "payee_payer", length = 200)
    private String payeePayer;
    @Column(name = "payment_method", length = 80)
    private String paymentMethod;
    @Column(name = "reference_number", length = 160)
    private String referenceNumber;
    @Column(name = "status", nullable = false, length = 16)
    private String status;
    @Column(name = "notes", columnDefinition = "text")
    private String notes;
    @Column(name = "is_reconciled", nullable = false)
    private boolean reconciled;
    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;
    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;
    @Column(name = "deleted_at")
    private Instant deletedAt;
    @Column(name = "server_revision", nullable = false, insertable = false, updatable = false)
    private long serverRevision;

    protected TransactionEntity() { }

    public TransactionEntity(String id, String ownerId, String sourceAccountId, String destinationAccountId,
                             String categoryId, TransactionType type, long amountMinor, String currencyCode,
                             Instant occurredAtUtc, LocalDate localDate, String timezoneId, String description,
                             String payeePayer, String paymentMethod, String referenceNumber,
                             TransactionStatus status, String notes) {
        this.id = id;
        this.ownerId = ownerId;
        this.sourceAccountId = sourceAccountId;
        this.destinationAccountId = destinationAccountId;
        this.categoryId = categoryId;
        this.type = type.value();
        this.amountMinor = amountMinor;
        this.currencyCode = currencyCode;
        this.occurredAtUtc = occurredAtUtc;
        this.localDate = localDate;
        this.timezoneId = timezoneId;
        this.description = description;
        this.payeePayer = payeePayer;
        this.paymentMethod = paymentMethod;
        this.referenceNumber = referenceNumber;
        this.status = status.value();
        this.notes = notes;
        this.reconciled = false;
    }

    public void update(String sourceAccountId, String destinationAccountId, String categoryId,
                       TransactionType type, long amountMinor, String currencyCode, Instant occurredAtUtc,
                       LocalDate localDate, String timezoneId, String description, String payeePayer,
                       String paymentMethod, String referenceNumber, TransactionStatus status, String notes) {
        this.sourceAccountId = sourceAccountId;
        this.destinationAccountId = destinationAccountId;
        this.categoryId = categoryId;
        this.type = type.value();
        this.amountMinor = amountMinor;
        this.currencyCode = currencyCode;
        this.occurredAtUtc = occurredAtUtc;
        this.localDate = localDate;
        this.timezoneId = timezoneId;
        this.description = description;
        this.payeePayer = payeePayer;
        this.paymentMethod = paymentMethod;
        this.referenceNumber = referenceNumber;
        this.status = status.value();
        this.notes = notes;
    }

    public void softDelete(Instant at) { this.deletedAt = at; }
    @PrePersist void beforeInsert() { Instant now = Instant.now(); if (createdAt == null) createdAt = now; updatedAt = now; }
    @PreUpdate void beforeUpdate() { updatedAt = Instant.now(); }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getSourceAccountId() { return sourceAccountId; }
    public String getDestinationAccountId() { return destinationAccountId; }
    public String getCategoryId() { return categoryId; }
    public TransactionType getType() { return TransactionType.fromValue(type); }
    public long getAmountMinor() { return amountMinor; }
    public String getCurrencyCode() { return currencyCode; }
    public Instant getOccurredAtUtc() { return occurredAtUtc; }
    public LocalDate getLocalDate() { return localDate; }
    public String getTimezoneId() { return timezoneId; }
    public String getDescription() { return description; }
    public String getPayeePayer() { return payeePayer; }
    public String getPaymentMethod() { return paymentMethod; }
    public String getReferenceNumber() { return referenceNumber; }
    public TransactionStatus getStatus() { return TransactionStatus.fromValue(status); }
    public String getNotes() { return notes; }
    public boolean isReconciled() { return reconciled; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getUpdatedAt() { return updatedAt; }
    public Instant getDeletedAt() { return deletedAt; }
    public long getServerRevision() { return serverRevision; }
}
