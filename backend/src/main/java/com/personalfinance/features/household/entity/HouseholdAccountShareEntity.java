package com.personalfinance.features.household.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.Table;

import java.time.Instant;

@Entity
@Table(name = "household_account_shares")
public class HouseholdAccountShareEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;

    @Column(name = "household_id", nullable = false, length = 128, updatable = false)
    private String householdId;

    @Column(name = "account_id", nullable = false, length = 128, updatable = false)
    private String accountId;

    @Column(name = "owner_user_id", nullable = false, length = 128, updatable = false)
    private String ownerUserId;

    @Column(name = "permission", nullable = false, length = 24)
    private String permission;

    @Column(name = "shared_at", nullable = false, updatable = false)
    private Instant sharedAt;

    @Column(name = "revoked_at")
    private Instant revokedAt;

    protected HouseholdAccountShareEntity() { }

    public HouseholdAccountShareEntity(
            String id,
            String householdId,
            String accountId,
            String ownerUserId,
            String permission) {
        this.id = id;
        this.householdId = householdId;
        this.accountId = accountId;
        this.ownerUserId = ownerUserId;
        this.permission = permission;
    }

    public void reactivate(String permission) {
        this.permission = permission;
        this.revokedAt = null;
    }

    public void revoke(Instant at) { this.revokedAt = at; }

    @PrePersist
    void beforeInsert() {
        if (sharedAt == null) sharedAt = Instant.now();
    }

    public String getId() { return id; }
    public String getHouseholdId() { return householdId; }
    public String getAccountId() { return accountId; }
    public String getOwnerUserId() { return ownerUserId; }
    public String getPermission() { return permission; }
    public Instant getSharedAt() { return sharedAt; }
    public Instant getRevokedAt() { return revokedAt; }
    public boolean isActive() { return revokedAt == null; }
}
