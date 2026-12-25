package com.personalfinance.features.accounts.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.Table;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

import java.time.Instant;

@Entity
@Table(name = "account_adjustments")
public class AccountAdjustmentEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;

    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;

    @Column(name = "account_id", nullable = false, length = 128, updatable = false)
    private String accountId;

    @Column(name = "transaction_id", length = 128, updatable = false)
    private String transactionId;

    @Column(name = "previous_balance_minor", nullable = false, updatable = false)
    private long previousBalanceMinor;

    @Column(name = "new_balance_minor", nullable = false, updatable = false)
    private long newBalanceMinor;

    @Column(name = "adjustment_delta_minor", nullable = false, updatable = false)
    private long adjustmentDeltaMinor;

    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "currency_code", nullable = false, length = 3, updatable = false, columnDefinition = "char(3)")
    private String currencyCode;

    @Column(name = "adjustment_type", nullable = false, length = 16, updatable = false)
    private String adjustmentType;

    @Column(name = "reason", nullable = false, columnDefinition = "text", updatable = false)
    private String reason;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    protected AccountAdjustmentEntity() {
    }

    public AccountAdjustmentEntity(
            String id,
            String ownerId,
            String accountId,
            String transactionId,
            long previousBalanceMinor,
            long newBalanceMinor,
            long adjustmentDeltaMinor,
            String currencyCode,
            String adjustmentType,
            String reason) {
        this.id = id;
        this.ownerId = ownerId;
        this.accountId = accountId;
        this.transactionId = transactionId;
        this.previousBalanceMinor = previousBalanceMinor;
        this.newBalanceMinor = newBalanceMinor;
        this.adjustmentDeltaMinor = adjustmentDeltaMinor;
        this.currencyCode = currencyCode;
        this.adjustmentType = adjustmentType;
        this.reason = reason;
    }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getAccountId() { return accountId; }
    public String getTransactionId() { return transactionId; }
    public long getPreviousBalanceMinor() { return previousBalanceMinor; }
    public long getNewBalanceMinor() { return newBalanceMinor; }
    public long getAdjustmentDeltaMinor() { return adjustmentDeltaMinor; }
    public String getCurrencyCode() { return currencyCode; }
    public String getAdjustmentType() { return adjustmentType; }
    public String getReason() { return reason; }
    public Instant getCreatedAt() { return createdAt; }

    @PrePersist
    void beforeInsert() {
        if (createdAt == null) {
            createdAt = Instant.now();
        }
    }
}
