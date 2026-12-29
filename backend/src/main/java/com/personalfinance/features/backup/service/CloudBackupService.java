package com.personalfinance.features.backup.service;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.backup.dto.CloudBackupDtos.CloudBackupProviderStatusResponse;
import com.personalfinance.features.backup.dto.CloudBackupDtos.CloudBackupRecordResponse;
import com.personalfinance.features.backup.entity.CloudBackupRecordEntity;
import com.personalfinance.features.backup.provider.CloudBackupBlockedException;
import com.personalfinance.features.backup.provider.CloudBackupStorageProvider;
import com.personalfinance.features.backup.repository.CloudBackupRecordRepository;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.HexFormat;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

/**
 * Manages owner-scoped encrypted cloud backup metadata and ciphertext transfers.
 * Rejects any plaintext payload before storage and never stores passphrases or keys.
 */
@Service
public class CloudBackupService {
    private static final String EXPECTED_FORMAT = "personal-finance-encrypted-backup";

    private final CloudBackupRecordRepository repository;
    private final CloudBackupStorageProvider storageProvider;
    private final ObjectMapper objectMapper;
    private final long maxBackupBytes;
    private final long quotaBytesPerUser;
    private final int retentionDays;

    public CloudBackupService(
            CloudBackupRecordRepository repository,
            CloudBackupStorageProvider storageProvider,
            ObjectMapper objectMapper,
            @Value("${app.backup.max-backup-bytes:52428800}") long maxBackupBytes,
            @Value("${app.backup.quota-bytes-per-user:268435456}") long quotaBytesPerUser,
            @Value("${app.backup.retention-days:90}") int retentionDays) {
        this.repository = repository;
        this.storageProvider = storageProvider;
        this.objectMapper = objectMapper;
        this.maxBackupBytes = maxBackupBytes > 0 ? maxBackupBytes : 52428800L;
        this.quotaBytesPerUser = quotaBytesPerUser > 0 ? quotaBytesPerUser : 268435456L;
        this.retentionDays = retentionDays > 0 ? retentionDays : 90;
    }

    @Transactional(readOnly = true)
    public CloudBackupProviderStatusResponse providerStatus() {
        boolean configured = storageProvider.isConfigured();
        return new CloudBackupProviderStatusResponse(
                storageProvider.providerName(),
                configured,
                configured ? "ready" : "blocked",
                maxBackupBytes,
                quotaBytesPerUser,
                retentionDays,
                configured
                        ? "Cloud backup provider '" + storageProvider.providerName() + "' is active."
                        : "Live cloud backup storage is BLOCKED: no external cloud object-storage provider is configured. "
                        + "Client-side envelope encryption and local backups remain active.");
    }

    @Transactional
    public CloudBackupRecordResponse uploadEncryptedBackup(
            String ownerId,
            int schemaVersion,
            String idempotencyKey,
            byte[] encryptedEnvelopeBytes) {
        if (encryptedEnvelopeBytes == null || encryptedEnvelopeBytes.length == 0) {
            throw new IllegalArgumentException("Encrypted backup payload is empty.");
        }
        if (encryptedEnvelopeBytes.length > maxBackupBytes) {
            throw new IllegalArgumentException("Encrypted backup exceeds maximum permitted size.");
        }
        if (schemaVersion < 1) {
            throw new IllegalArgumentException("Valid schemaVersion is required.");
        }

        EnvelopeHeader header = validateEncryptedEnvelope(encryptedEnvelopeBytes);
        String cleanKey = idempotencyKey == null || idempotencyKey.isBlank() ? null : idempotencyKey.trim();
        if (cleanKey != null) {
            Optional<CloudBackupRecordEntity> existing =
                    repository.findByOwnerIdAndIdempotencyKeyAndDeletedAtIsNull(ownerId, cleanKey);
            if (existing.isPresent()) {
                return toResponse(existing.get());
            }
        }

        long usedBytes = repository.findAllByOwnerIdAndDeletedAtIsNullOrderByCreatedAtDesc(ownerId).stream()
                .filter(r -> "uploaded".equals(r.getUploadStatus()))
                .mapToLong(CloudBackupRecordEntity::getByteSize)
                .sum();
        if (usedBytes + encryptedEnvelopeBytes.length > quotaBytesPerUser) {
            throw new IllegalArgumentException("User cloud backup storage quota exceeded.");
        }

        String id = UUID.randomUUID().toString();
        String sha256 = sha256Hex(encryptedEnvelopeBytes);
        Instant retention = Instant.now().plus(retentionDays, ChronoUnit.DAYS);

        CloudBackupRecordEntity entity = new CloudBackupRecordEntity(
                id,
                ownerId,
                storageProvider.providerName(),
                null,
                header.formatVersion(),
                header.cipherSuite(),
                schemaVersion,
                sha256,
                encryptedEnvelopeBytes.length,
                "pending",
                cleanKey,
                retention);

        try {
            String objectKey = storageProvider.putCiphertext(ownerId, id, encryptedEnvelopeBytes);
            entity.markUploaded(storageProvider.providerName(), objectKey);
        } catch (CloudBackupBlockedException blocked) {
            entity.markBlocked(storageProvider.providerName(), blocked.getCode(), blocked.getMessage());
        }

        return toResponse(repository.saveAndFlush(entity));
    }

    @Transactional(readOnly = true)
    public List<CloudBackupRecordResponse> list(String ownerId) {
        return repository.findAllByOwnerIdAndDeletedAtIsNullOrderByCreatedAtDesc(ownerId)
                .stream()
                .map(CloudBackupService::toResponse)
                .toList();
    }

    @Transactional(readOnly = true)
    public CloudBackupRecordResponse get(String ownerId, String id) {
        return toResponse(findOwned(ownerId, id));
    }

    @Transactional(readOnly = true)
    public byte[] downloadCiphertext(String ownerId, String id) {
        CloudBackupRecordEntity entity = findOwned(ownerId, id);
        if (!"uploaded".equals(entity.getUploadStatus()) || entity.getObjectKey() == null) {
            throw new CloudBackupBlockedException(
                    "BACKUP_NOT_AVAILABLE_IN_CLOUD",
                    "Encrypted backup is not stored in remote cloud storage (status: " + entity.getUploadStatus() + ").");
        }
        byte[] bytes = storageProvider.getCiphertext(ownerId, entity.getObjectKey());
        String actualSha = sha256Hex(bytes);
        if (bytes.length != entity.getByteSize() || !actualSha.equals(entity.getCiphertextSha256())) {
            throw new IllegalStateException("Downloaded cloud backup failed SHA-256 integrity verification.");
        }
        return bytes;
    }

    @Transactional
    public void deleteBackup(String ownerId, String id) {
        CloudBackupRecordEntity entity = findOwned(ownerId, id);
        if ("uploaded".equals(entity.getUploadStatus()) && entity.getObjectKey() != null && storageProvider.isConfigured()) {
            storageProvider.deleteCiphertext(ownerId, entity.getObjectKey());
        }
        entity.markDeleted(Instant.now());
        repository.saveAndFlush(entity);
    }

    private CloudBackupRecordEntity findOwned(String ownerId, String id) {
        return repository.findByIdAndOwnerIdAndDeletedAtIsNull(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Cloud backup record not found."));
    }

    private EnvelopeHeader validateEncryptedEnvelope(byte[] bytes) {
        try {
            JsonNode node = objectMapper.readTree(new String(bytes, StandardCharsets.UTF_8));
            if (node == null || !node.isObject()) {
                throw new IllegalArgumentException("Backup payload is not a valid encrypted envelope.");
            }
            String format = node.path("format").asText("");
            if (!EXPECTED_FORMAT.equals(format)) {
                throw new IllegalArgumentException("Plaintext or unencrypted backups cannot be uploaded to cloud storage.");
            }
            int version = node.path("version").asInt(-1);
            if (version != 1 && version != 2) {
                throw new IllegalArgumentException("Unsupported encrypted backup envelope version: " + version);
            }
            String cipher = node.path("cipher").asText("");
            String ciphertext = node.path("ciphertext").asText("");
            String tag = node.path("tag").asText("");
            if (cipher.isBlank() || ciphertext.isBlank() || tag.isBlank()) {
                throw new IllegalArgumentException("Encrypted backup envelope is missing required ciphertext or authentication tag.");
            }
            if (version == 2 && node.path("wrappedDek").asText("").isBlank()) {
                throw new IllegalArgumentException("Version 2 envelope backup is missing wrapped DEK.");
            }
            return new EnvelopeHeader(version, cipher);
        } catch (IllegalArgumentException ex) {
            throw ex;
        } catch (Exception ex) {
            throw new IllegalArgumentException("Encrypted backup envelope could not be parsed.", ex);
        }
    }

    private static String sha256Hex(byte[] bytes) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes));
        } catch (NoSuchAlgorithmException ex) {
            throw new IllegalStateException("SHA-256 unavailable.", ex);
        }
    }

    private static CloudBackupRecordResponse toResponse(CloudBackupRecordEntity e) {
        return new CloudBackupRecordResponse(
                e.getId(),
                e.getProviderName(),
                e.getObjectKey(),
                e.getFormatVersion(),
                e.getCipherSuite(),
                e.getSchemaVersion(),
                e.getCiphertextSha256(),
                e.getByteSize(),
                e.getUploadStatus(),
                e.getRetentionExpiresAt(),
                e.getErrorCode(),
                e.getErrorMessage(),
                e.getCreatedAt(),
                e.getUpdatedAt());
    }

    private record EnvelopeHeader(int formatVersion, String cipherSuite) { }
}
