
package com.personalfinance.features.authentication.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

import java.time.Instant;

@Entity
@Table(name = "refresh_tokens")
public class RefreshTokenEntity {

    @Id
    @Column(name = "id", length = 128)
    private String id;

    @Column(name = "owner_id", nullable = false, length = 128)
    private String ownerId;

    @Column(name = "device_id", nullable = false, length = 128)
    private String deviceId;

    @Column(name = "family_id", nullable = false, length = 128)
    private String familyId;

    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "token_hash", nullable = false, unique = true, length = 64, columnDefinition = "char(64)")
    private String tokenHash;

    @Column(name = "issued_at", nullable = false, insertable = false, updatable = false)
    private Instant issuedAt;

    @Column(name = "expires_at", nullable = false)
    private Instant expiresAt;

    @Column(name = "revoked_at")
    private Instant revokedAt;

    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "replaced_by_hash", length = 64, columnDefinition = "char(64)")
    private String replacedByHash;

    protected RefreshTokenEntity() {
    }

    public RefreshTokenEntity(
            String id, String ownerId, String deviceId, String familyId, String tokenHash, Instant expiresAt) {
        this.id = id;
        this.ownerId = ownerId;
        this.deviceId = deviceId;
        this.familyId = familyId;
        this.tokenHash = tokenHash;
        this.expiresAt = expiresAt;
    }

    public String getOwnerId() { return ownerId; }
    public String getDeviceId() { return deviceId; }
    public String getFamilyId() { return familyId; }
    public String getTokenHash() { return tokenHash; }
    public Instant getExpiresAt() { return expiresAt; }
    public Instant getRevokedAt() { return revokedAt; }

    public void rotate(String nextHash) {
        this.revokedAt = Instant.now();
        this.replacedByHash = nextHash;
    }

    public void revoke() { this.revokedAt = Instant.now(); }
}
