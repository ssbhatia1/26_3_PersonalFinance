package com.personalfinance.features.loans.entity;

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
@Table(name = "loans")
public class LoanEntity {
    @Id @Column(name = "id", nullable = false, length = 128)
    private String id;
    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;
    @Column(name = "account_id", nullable = false, length = 128, updatable = false)
    private String accountId;
    @Column(name = "borrower_lender_name", nullable = false, length = 200)
    private String borrowerLenderName;
    @Column(name = "loan_type", nullable = false, length = 24)
    private String loanType;
    @Column(name = "principal_minor", nullable = false, updatable = false)
    private long principalMinor;
    @Column(name = "outstanding_minor", nullable = false)
    private long outstandingMinor;
    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "currency_code", nullable = false, length = 3, columnDefinition = "char(3)", updatable = false)
    private String currencyCode;
    @Column(name = "interest_rate", nullable = false, precision = 9, scale = 6)
    private BigDecimal interestRate;
    @Column(name = "is_flexible_interest", nullable = false)
    private boolean flexibleInterest;
    @Column(name = "term_months", nullable = false)
    private int termMonths;
    @Column(name = "emi_amount_minor", nullable = false)
    private long emiAmountMinor;
    @Column(name = "start_date", nullable = false)
    private LocalDate startDate;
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

    protected LoanEntity() { }

    public LoanEntity(String id, String ownerId, String accountId, String borrowerLenderName,
            LoanType loanType, long principalMinor, String currencyCode, BigDecimal interestRate,
            boolean flexibleInterest, int termMonths, long emiAmountMinor, LocalDate startDate,
            LoanStatus status) {
        this.id = id;
        this.ownerId = ownerId;
        this.accountId = accountId;
        this.borrowerLenderName = borrowerLenderName;
        this.loanType = loanType.value();
        this.principalMinor = principalMinor;
        this.outstandingMinor = principalMinor;
        this.currencyCode = currencyCode;
        this.interestRate = interestRate;
        this.flexibleInterest = flexibleInterest;
        this.termMonths = termMonths;
        this.emiAmountMinor = emiAmountMinor;
        this.startDate = startDate;
        this.status = status.value();
    }

    public void updateMetadata(String borrowerLenderName, LoanType loanType, BigDecimal interestRate,
            boolean flexibleInterest, int termMonths, long emiAmountMinor, LocalDate startDate,
            LoanStatus status) {
        this.borrowerLenderName = borrowerLenderName;
        this.loanType = loanType.value();
        this.interestRate = interestRate;
        this.flexibleInterest = flexibleInterest;
        this.termMonths = termMonths;
        this.emiAmountMinor = emiAmountMinor;
        this.startDate = startDate;
        this.status = status.value();
    }

    public void softDelete(Instant at) { this.deletedAt = at; }
    public void setOutstandingMinor(long outstandingMinor) {
        if (outstandingMinor < 0) throw new IllegalArgumentException("Outstanding principal cannot be negative");
        this.outstandingMinor = outstandingMinor;
    }
    @PrePersist void beforeInsert() { Instant now = Instant.now(); if (createdAt == null) createdAt = now; updatedAt = now; }
    @PreUpdate void beforeUpdate() { updatedAt = Instant.now(); }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getAccountId() { return accountId; }
    public String getBorrowerLenderName() { return borrowerLenderName; }
    public LoanType getLoanType() { return LoanType.fromValue(loanType); }
    public long getPrincipalMinor() { return principalMinor; }
    public long getOutstandingMinor() { return outstandingMinor; }
    public String getCurrencyCode() { return currencyCode; }
    public BigDecimal getInterestRate() { return interestRate; }
    public boolean isFlexibleInterest() { return flexibleInterest; }
    public int getTermMonths() { return termMonths; }
    public long getEmiAmountMinor() { return emiAmountMinor; }
    public LocalDate getStartDate() { return startDate; }
    public LoanStatus getStatus() { return LoanStatus.fromValue(status); }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getUpdatedAt() { return updatedAt; }
    public Instant getDeletedAt() { return deletedAt; }
    public long getServerRevision() { return serverRevision; }
}
