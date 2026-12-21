package com.personalfinance.features.investments.entity;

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
@Table(name = "investments")
public class InvestmentEntity {
    @Id @Column(name = "id", nullable = false, length = 128)
    private String id;
    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;
    @Column(name = "name", nullable = false, length = 160)
    private String name;
    @Column(name = "type", nullable = false, length = 32)
    private String type;
    @Column(name = "account_id", length = 128)
    private String accountId;
    @Column(name = "invested_minor", nullable = false)
    private long investedMinor;
    @Column(name = "current_value_minor", nullable = false)
    private long currentValueMinor;
    @Column(name = "maturity_amount_minor")
    private Long maturityAmountMinor;
    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "currency_code", nullable = false, length = 3, columnDefinition = "char(3)")
    private String currencyCode;
    @Column(name = "expected_return_rate", nullable = false, precision = 9, scale = 6)
    private BigDecimal expectedReturnRate;
    @Column(name = "start_date", nullable = false)
    private LocalDate startDate;
    @Column(name = "maturity_date")
    private LocalDate maturityDate;
    @Column(name = "frequency", length = 24)
    private String frequency;
    @Column(name = "notes", columnDefinition = "text")
    private String notes;
    @Column(name = "status", nullable = false, length = 16)
    private String status;
    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;
    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;
    @Column(name = "deleted_at")
    private Instant deletedAt;
    @Column(name = "server_revision", nullable = false)
    private long serverRevision;

    protected InvestmentEntity() { }

    public InvestmentEntity(String id, String ownerId, String name, InvestmentType type, String accountId,
                            long investedMinor, long currentValueMinor, Long maturityAmountMinor,
                            String currencyCode, BigDecimal expectedReturnRate, LocalDate startDate,
                            LocalDate maturityDate, String frequency, String notes, InvestmentStatus status) {
        this.id = id;
        this.ownerId = ownerId;
        this.name = name;
        this.type = type.value();
        this.accountId = accountId;
        this.investedMinor = investedMinor;
        this.currentValueMinor = currentValueMinor;
        this.maturityAmountMinor = maturityAmountMinor;
        this.currencyCode = currencyCode;
        this.expectedReturnRate = expectedReturnRate;
        this.startDate = startDate;
        this.maturityDate = maturityDate;
        this.frequency = frequency;
        this.notes = notes;
        this.status = status.value();
    }

    public void update(String name, InvestmentType type, String accountId, long investedMinor,
                       long currentValueMinor, Long maturityAmountMinor, BigDecimal expectedReturnRate,
                       LocalDate startDate, LocalDate maturityDate, String frequency, String notes,
                       InvestmentStatus status) {
        this.name = name;
        this.type = type.value();
        this.accountId = accountId;
        this.investedMinor = investedMinor;
        this.currentValueMinor = currentValueMinor;
        this.maturityAmountMinor = maturityAmountMinor;
        this.expectedReturnRate = expectedReturnRate;
        this.startDate = startDate;
        this.maturityDate = maturityDate;
        this.frequency = frequency;
        this.notes = notes;
        this.status = status.value();
    }

    public void softDelete(Instant at) { this.deletedAt = at; }
    @PrePersist void beforeInsert() { Instant now = Instant.now(); if (createdAt == null) createdAt = now; updatedAt = now; }
    @PreUpdate void beforeUpdate() { updatedAt = Instant.now(); }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getName() { return name; }
    public InvestmentType getType() { return InvestmentType.fromValue(type); }
    public String getAccountId() { return accountId; }
    public long getInvestedMinor() { return investedMinor; }
    public long getCurrentValueMinor() { return currentValueMinor; }
    public Long getMaturityAmountMinor() { return maturityAmountMinor; }
    public String getCurrencyCode() { return currencyCode; }
    public BigDecimal getExpectedReturnRate() { return expectedReturnRate; }
    public LocalDate getStartDate() { return startDate; }
    public LocalDate getMaturityDate() { return maturityDate; }
    public String getFrequency() { return frequency; }
    public String getNotes() { return notes; }
    public InvestmentStatus getStatus() { return InvestmentStatus.fromValue(status); }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getUpdatedAt() { return updatedAt; }
    public Instant getDeletedAt() { return deletedAt; }
    public long getServerRevision() { return serverRevision; }
}
