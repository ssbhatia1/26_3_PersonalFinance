package com.personalfinance.features.attachments.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.Table;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

import java.time.Instant;

@Entity
@Table(name = "attachments")
public class AttachmentEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;

    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;

    @Column(name = "transaction_id", length = 128)
    private String transactionId;

    @Column(name = "account_id", length = 128)
    private String accountId;

    @Column(name = "file_name", nullable = false, length = 255)
    private String fileName;

    @Column(name = "content_type", nullable = false, length = 160)
    private String contentType;

    @Column(name = "file_size", nullable = false)
    private long fileSize;

    @Column(name = "storage_ref", nullable = false, columnDefinition = "text")
    private String storageRef;

    @JdbcTypeCode(SqlTypes.VARBINARY)
    @Column(name = "checksum_sha256", nullable = false, columnDefinition = "bytea")
    private byte[] checksumSha256;

    @Column(name = "uploaded_at", nullable = false, updatable = false)
    private Instant uploadedAt;

    @Column(name = "deleted_at")
    private Instant deletedAt;

    @Column(name = "server_revision", nullable = false, insertable = false, updatable = false)
    private long serverRevision;

    protected AttachmentEntity() {
    }

    public AttachmentEntity(
            String id,
            String ownerId,
            String transactionId,
            String accountId,
            String fileName,
            String contentType,
            long fileSize,
            String storageRef,
            byte[] checksumSha256) {
        this.id = id;
        this.ownerId = ownerId;
        this.transactionId = transactionId;
        this.accountId = accountId;
        this.fileName = fileName;
        this.contentType = contentType;
        this.fileSize = fileSize;
        this.storageRef = storageRef;
        this.checksumSha256 = checksumSha256.clone();
    }

    @PrePersist
    void beforeInsert() {
        if (uploadedAt == null) {
            uploadedAt = Instant.now();
        }
    }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getTransactionId() { return transactionId; }
    public String getAccountId() { return accountId; }
    public String getFileName() { return fileName; }
    public String getContentType() { return contentType; }
    public long getFileSize() { return fileSize; }
    public String getStorageRef() { return storageRef; }
    public byte[] getChecksumSha256() { return checksumSha256.clone(); }
    public Instant getUploadedAt() { return uploadedAt; }
    public Instant getDeletedAt() { return deletedAt; }
    public long getServerRevision() { return serverRevision; }

    public void softDelete(Instant at) {
        deletedAt = at;
    }
}
