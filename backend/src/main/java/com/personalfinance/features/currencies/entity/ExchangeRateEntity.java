package com.personalfinance.features.currencies.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.PreUpdate;
import jakarta.persistence.Table;

import java.math.BigDecimal;
import java.sql.Types;

import org.hibernate.annotations.JdbcTypeCode;
import java.time.Instant;

@Entity
@Table(name = "exchange_rates")
public class ExchangeRateEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;

    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;

    @JdbcTypeCode(Types.CHAR)
    @Column(name = "base_currency", nullable = false, length = 3)
    private String baseCurrency;

    @JdbcTypeCode(Types.CHAR)
    @Column(name = "quote_currency", nullable = false, length = 3)
    private String quoteCurrency;

    @Column(name = "rate", nullable = false, precision = 19, scale = 8)
    private BigDecimal rate;

    @Column(name = "source", nullable = false, length = 120)
    private String source;

    @Column(name = "effective_at_utc", nullable = false)
    private Instant effectiveAtUtc;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;

    protected ExchangeRateEntity() {
    }

    public ExchangeRateEntity(
            String id,
            String ownerId,
            String baseCurrency,
            String quoteCurrency,
            BigDecimal rate,
            String source,
            Instant effectiveAtUtc
    ) {
        this.id = id;
        this.ownerId = ownerId;
        this.baseCurrency = baseCurrency;
        this.quoteCurrency = quoteCurrency;
        this.rate = rate;
        this.source = source;
        this.effectiveAtUtc = effectiveAtUtc;
    }

    public void updateRate(BigDecimal rate, String source, Instant effectiveAtUtc) {
        this.rate = rate;
        this.source = source;
        this.effectiveAtUtc = effectiveAtUtc;
    }

    @PrePersist
    void onCreate() {
        Instant now = Instant.now();
        if (this.createdAt == null) {
            this.createdAt = now;
        }
        this.updatedAt = now;
    }

    @PreUpdate
    void onUpdate() {
        this.updatedAt = Instant.now();
    }

    public String getId() {
        return id;
    }

    public String getOwnerId() {
        return ownerId;
    }

    public String getBaseCurrency() {
        return baseCurrency;
    }

    public String getQuoteCurrency() {
        return quoteCurrency;
    }

    public BigDecimal getRate() {
        return rate;
    }

    public String getSource() {
        return source;
    }

    public Instant getEffectiveAtUtc() {
        return effectiveAtUtc;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public Instant getUpdatedAt() {
        return updatedAt;
    }
}
