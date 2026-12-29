package com.personalfinance.features.backup.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.PreUpdate;
import jakarta.persistence.Table;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

import java.time.Instant;

@Entity
@Table(name = "cloud_backup_records")
public class CloudBackupRecordEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;

    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;

    @Column(name = "provider_name", nullable = false, length = 64)
    private String providerName;

    @Column(name = "object_key", length = 512)
    private String objectKey;

    @Column(name = "format_version", nullable = false)
    private int formatVersion;

    @Column(name = "cipher_suite", nullable = false, length = 64)
    private String cipherSuite;

    @Column(name = "schema_version", nullable = false)
    private int schemaVersion;

    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "ciphertext_sha256", nullable = false, length = 64, columnDefinition = "char(64)")
    private String ciphertextSha256;

    @Column(name = "byte_size", nullable = false)
    private long byteSize;

    @Column(name = "upload_status", nullable = false, length = 24)
    private String uploadStatus;

    @Column(name = "idempotency_key", length = 160)
    private String idempotencyKey;

    @Column(name = "retention_expires_at")
    private Instant retentionExpiresAt;

    @Column(name = "error_code", length = 80)
    private String errorCode;

    @Column(name = "error_message", length = 1000)
    private String errorMessage;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;

    @Column(name = "deleted_at")
    private Instant deletedAt;

    protected CloudBackupRecordEntity() { }

    public CloudBackupRecordEntity(
            String id,
            String ownerId,
            String providerName,
            String objectKey,
            int formatVersion,
            String cipherSuite,
            int schemaVersion,
            String ciphertextSha256,
            long byteSize,
            String uploadStatus,
            String idempotencyKey,
            Instant retentionExpiresAt) {
        this.id = id;
        this.ownerId = ownerId;
        this.providerName = providerName;
        this.objectKey = objectKey;
        this.formatVersion = formatVersion;
        this.cipherSuite = cipherSuite;
        this.schemaVersion = schemaVersion;
        this.ciphertextSha256 = ciphertextSha256;
        this.byteSize = byteSize;
        this.uploadStatus = uploadStatus;
        this.idempotencyKey = idempotencyKey;
        this.retentionExpiresAt = retentionExpiresAt;
    }

    public void markUploaded(String providerName, String objectKey) {
        this.providerName = providerName;
        this.objectKey = objectKey;
        this.uploadStatus = "uploaded";
        this.errorCode = null;
        this.errorMessage = null;
    }

    public void markBlocked(String providerName, String errorCode, String errorMessage) {
        this.providerName = providerName;
        this.uploadStatus = "blocked";
        this.errorCode = errorCode;
        this.errorMessage = errorMessage != null && errorMessage.length() > 1000
                ? errorMessage.substring(0, 1000) : errorMessage;
    }

    public void markDeleted(Instant at) {
        this.uploadStatus = "deleted";
        this.deletedAt = at;
    }

    @PrePersist
    void beforeInsert() {
        Instant now = Instant.now();
        if (createdAt == null) createdAt = now;
        updatedAt = now;
    }

    @PreUpdate
    void beforeUpdate() {
        updatedAt = Instant.now();
    }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getProviderName() { return providerName; }
    public String getObjectKey() { return objectKey; }
    public int getFormatVersion() { return formatVersion; }
    public String getCipherSuite() { return cipherSuite; }
    public int getSchemaVersion() { return schemaVersion; }
    public String getCiphertextSha256() { return ciphertextSha256; }
    public long getByteSize() { return byteSize; }
    public String getUploadStatus() { return uploadStatus; }
    public String getIdempotencyKey() { return idempotencyKey; }
    public Instant getRetentionExpiresAt() { return retentionExpiresAt; }
    public String getErrorCode() { return errorCode; }
    public String getErrorMessage() { return errorMessage; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getUpdatedAt() { return updatedAt; }
    public Instant getDeletedAt() { return deletedAt; }
}
