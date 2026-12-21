package com.personalfinance.features.loans.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.Table;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

import java.time.Instant;
import java.time.LocalDate;

@Entity
@Table(name = "loan_repayments")
public class LoanRepaymentEntity {
    @Id @Column(name = "id", nullable = false, length = 128)
    private String id;
    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;
    @Column(name = "loan_id", nullable = false, length = 128, updatable = false)
    private String loanId;
    @Column(name = "account_id", nullable = false, length = 128)
    private String accountId;
    @Column(name = "transaction_id", length = 128, updatable = false)
    private String transactionId;
    @Column(name = "payment_minor", nullable = false)
    private long paymentMinor;
    @Column(name = "principal_minor", nullable = false)
    private long principalMinor;
    @Column(name = "interest_minor", nullable = false)
    private long interestMinor;
    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "currency_code", nullable = false, length = 3, columnDefinition = "char(3)")
    private String currencyCode;
    @Column(name = "payment_date", nullable = false)
    private LocalDate paymentDate;
    @Column(name = "notes", columnDefinition = "text")
    private String notes;
    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    protected LoanRepaymentEntity() { }

    public LoanRepaymentEntity(String id, String ownerId, String loanId, String accountId, String transactionId,
                               long paymentMinor, long principalMinor, long interestMinor, String currencyCode,
                               LocalDate paymentDate, String notes) {
        this.id = id;
        this.ownerId = ownerId;
        this.loanId = loanId;
        this.accountId = accountId;
        this.transactionId = transactionId;
        this.paymentMinor = paymentMinor;
        this.principalMinor = principalMinor;
        this.interestMinor = interestMinor;
        this.currencyCode = currencyCode;
        this.paymentDate = paymentDate;
        this.notes = notes;
    }

    public void update(String accountId, long paymentMinor, long principalMinor, long interestMinor,
                       LocalDate paymentDate, String notes) {
        this.accountId = accountId;
        this.paymentMinor = paymentMinor;
        this.principalMinor = principalMinor;
        this.interestMinor = interestMinor;
        this.paymentDate = paymentDate;
        this.notes = notes;
    }

    @PrePersist void beforeInsert() { if (createdAt == null) createdAt = Instant.now(); }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getLoanId() { return loanId; }
    public String getAccountId() { return accountId; }
    public String getTransactionId() { return transactionId; }
    public long getPaymentMinor() { return paymentMinor; }
    public long getPrincipalMinor() { return principalMinor; }
    public long getInterestMinor() { return interestMinor; }
    public String getCurrencyCode() { return currencyCode; }
    public LocalDate getPaymentDate() { return paymentDate; }
    public String getNotes() { return notes; }
    public Instant getCreatedAt() { return createdAt; }
}
