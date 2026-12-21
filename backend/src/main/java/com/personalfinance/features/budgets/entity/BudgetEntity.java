package com.personalfinance.features.budgets.entity;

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
@Table(name = "budgets")
public class BudgetEntity {
    @Id @Column(name = "id", nullable = false, length = 128)
    private String id;
    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;
    @Column(name = "name", length = 160)
    private String name;
    @Column(name = "scope", nullable = false, length = 16)
    private String scope;
    @Column(name = "period_type", nullable = false, length = 16)
    private String periodType;
    @Column(name = "category_id", length = 128)
    private String categoryId;
    @Column(name = "account_id", length = 128)
    private String accountId;
    @Column(name = "amount_limit_minor", nullable = false)
    private long amountLimitMinor;
    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "currency_code", nullable = false, length = 3, columnDefinition = "char(3)")
    private String currencyCode;
    @Column(name = "start_date", nullable = false)
    private LocalDate startDate;
    @Column(name = "end_date", nullable = false)
    private LocalDate endDate;
    @Column(name = "is_recurring", nullable = false)
    private boolean recurring;
    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;
    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;
    @Column(name = "deleted_at")
    private Instant deletedAt;
    @Column(name = "server_revision", nullable = false)
    private long serverRevision;

    protected BudgetEntity() { }

    public BudgetEntity(String id, String ownerId, String name, BudgetScope scope,
            BudgetPeriodType periodType, String categoryId, String accountId, long amountLimitMinor,
            String currencyCode, LocalDate startDate, LocalDate endDate, boolean recurring) {
        this.id = id;
        this.ownerId = ownerId;
        this.name = name;
        this.scope = scope.value();
        this.periodType = periodType.value();
        this.categoryId = categoryId;
        this.accountId = accountId;
        this.amountLimitMinor = amountLimitMinor;
        this.currencyCode = currencyCode;
        this.startDate = startDate;
        this.endDate = endDate;
        this.recurring = recurring;
    }

    public void update(String name, BudgetScope scope, BudgetPeriodType periodType, String categoryId,
            String accountId, long amountLimitMinor, String currencyCode, LocalDate startDate,
            LocalDate endDate, boolean recurring) {
        this.name = name;
        this.scope = scope.value();
        this.periodType = periodType.value();
        this.categoryId = categoryId;
        this.accountId = accountId;
        this.amountLimitMinor = amountLimitMinor;
        this.currencyCode = currencyCode;
        this.startDate = startDate;
        this.endDate = endDate;
        this.recurring = recurring;
    }

    public void softDelete(Instant at) { this.deletedAt = at; }
    @PrePersist void beforeInsert() { Instant now = Instant.now(); if (createdAt == null) createdAt = now; updatedAt = now; }
    @PreUpdate void beforeUpdate() { updatedAt = Instant.now(); }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getName() { return name; }
    public BudgetScope getScope() { return BudgetScope.fromValue(scope); }
    public BudgetPeriodType getPeriodType() { return BudgetPeriodType.fromValue(periodType); }
    public String getCategoryId() { return categoryId; }
    public String getAccountId() { return accountId; }
    public long getAmountLimitMinor() { return amountLimitMinor; }
    public String getCurrencyCode() { return currencyCode; }
    public LocalDate getStartDate() { return startDate; }
    public LocalDate getEndDate() { return endDate; }
    public boolean isRecurring() { return recurring; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getUpdatedAt() { return updatedAt; }
    public Instant getDeletedAt() { return deletedAt; }
    public long getServerRevision() { return serverRevision; }
}
