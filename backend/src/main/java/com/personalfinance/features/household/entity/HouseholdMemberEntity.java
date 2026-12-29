package com.personalfinance.features.household.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.PreUpdate;
import jakarta.persistence.Table;

import java.time.Instant;

@Entity
@Table(name = "household_members")
public class HouseholdMemberEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;

    @Column(name = "household_id", nullable = false, length = 128, updatable = false)
    private String householdId;

    @Column(name = "user_id", nullable = false, length = 128, updatable = false)
    private String userId;

    @Column(name = "role", nullable = false, length = 24)
    private String role;

    @Column(name = "status", nullable = false, length = 24)
    private String status;

    @Column(name = "invited_by_user_id", length = 128)
    private String invitedByUserId;

    @Column(name = "invited_email", length = 320)
    private String invitedEmail;

    @Column(name = "joined_at", nullable = false, updatable = false)
    private Instant joinedAt;

    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;

    protected HouseholdMemberEntity() { }

    public HouseholdMemberEntity(
            String id,
            String householdId,
            String userId,
            String role,
            String status,
            String invitedByUserId,
            String invitedEmail) {
        this.id = id;
        this.householdId = householdId;
        this.userId = userId;
        this.role = role;
        this.status = status;
        this.invitedByUserId = invitedByUserId;
        this.invitedEmail = invitedEmail;
    }

    public void updateRole(String role) { this.role = role; }
    public void updateStatus(String status) { this.status = status; }

    @PrePersist
    void beforeInsert() {
        Instant now = Instant.now();
        if (joinedAt == null) joinedAt = now;
        updatedAt = now;
    }

    @PreUpdate
    void beforeUpdate() { updatedAt = Instant.now(); }

    public String getId() { return id; }
    public String getHouseholdId() { return householdId; }
    public String getUserId() { return userId; }
    public String getRole() { return role; }
    public String getStatus() { return status; }
    public String getInvitedByUserId() { return invitedByUserId; }
    public String getInvitedEmail() { return invitedEmail; }
    public Instant getJoinedAt() { return joinedAt; }
    public Instant getUpdatedAt() { return updatedAt; }
}
