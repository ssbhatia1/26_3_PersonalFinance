package com.personalfinance.features.accounts.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.PreUpdate;
import jakarta.persistence.Table;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;

@Entity
@Table(name = "accounts")
public class AccountEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;

    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;

    @Column(name = "name", nullable = false, length = 160)
    private String name;

    @Column(name = "type", nullable = false, length = 48)
    private String type;

    @Column(name = "institution", length = 160)
    private String institution;

    @Column(name = "masked_reference", length = 80)
    private String maskedReference;

    @Column(name = "opening_balance_minor", nullable = false, updatable = false)
    private long openingBalanceMinor;

    @Column(name = "current_balance_minor", nullable = false)
    private long currentBalanceMinor;

    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "currency_code", nullable = false, length = 3, updatable = false, columnDefinition = "char(3)")
    private String currencyCode;

    @Column(name = "status", nullable = false, length = 16)
    private String status;

    @Column(name = "credit_limit_minor", nullable = false)
    private long creditLimitMinor;

    @Column(name = "interest_rate", nullable = false, precision = 9, scale = 6)
    private BigDecimal interestRate;

    @Column(name = "opened_at")
    private LocalDate openedAt;

    @Column(name = "notes", columnDefinition = "text")
    private String notes;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;

    @Column(name = "deleted_at")
    private Instant deletedAt;

    @Column(name = "server_revision", nullable = false, insertable = false, updatable = false)
    private long serverRevision;

    protected AccountEntity() {
    }

    public AccountEntity(
            String id,
            String ownerId,
            String name,
            String type,
            String institution,
            String maskedReference,
            long openingBalanceMinor,
            long currentBalanceMinor,
            String currencyCode,
            AccountStatus status,
            long creditLimitMinor,
            BigDecimal interestRate,
            LocalDate openedAt,
            String notes) {
        this.id = id;
        this.ownerId = ownerId;
        this.name = name;
        this.type = type;
        this.institution = institution;
        this.maskedReference = maskedReference;
        this.openingBalanceMinor = openingBalanceMinor;
        this.currentBalanceMinor = currentBalanceMinor;
        this.currencyCode = currencyCode;
        this.status = status.value();
        this.creditLimitMinor = creditLimitMinor;
        this.interestRate = interestRate;
        this.openedAt = openedAt;
        this.notes = notes;
    }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getName() { return name; }
    public String getType() { return type; }
    public String getInstitution() { return institution; }
    public String getMaskedReference() { return maskedReference; }
    public long getOpeningBalanceMinor() { return openingBalanceMinor; }
    public long getCurrentBalanceMinor() { return currentBalanceMinor; }
    public String getCurrencyCode() { return currencyCode; }
    public AccountStatus getStatus() { return AccountStatus.fromValue(status); }
    public long getCreditLimitMinor() { return creditLimitMinor; }
    public BigDecimal getInterestRate() { return interestRate; }
    public LocalDate getOpenedAt() { return openedAt; }
    public String getNotes() { return notes; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getUpdatedAt() { return updatedAt; }
    public Instant getDeletedAt() { return deletedAt; }
    public long getServerRevision() { return serverRevision; }

    public void updateMetadata(
            String name,
            String type,
            String institution,
            String maskedReference,
            AccountStatus status,
            long creditLimitMinor,
            BigDecimal interestRate,
            LocalDate openedAt,
            String notes) {
        this.name = name;
        this.type = type;
        this.institution = institution;
        this.maskedReference = maskedReference;
        this.status = status.value();
        this.creditLimitMinor = creditLimitMinor;
        this.interestRate = interestRate;
        this.openedAt = openedAt;
        this.notes = notes;
    }

    public void softDelete(Instant deletedAt) {
        this.deletedAt = deletedAt;
    }

    @PrePersist
    void beforeInsert() {
        Instant now = Instant.now();
        if (createdAt == null) {
            createdAt = now;
        }
        updatedAt = now;
    }

    @PreUpdate
    void beforeUpdate() {
        updatedAt = Instant.now();
    }
}
