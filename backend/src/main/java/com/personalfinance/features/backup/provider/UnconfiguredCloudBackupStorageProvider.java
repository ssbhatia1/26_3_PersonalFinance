package com.personalfinance.features.backup.provider;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

/**
 * Fail-closed cloud backup storage provider used when no external object storage
 * (S3, GCS, Azure Blob, etc.) or credentials are configured.
 */
@Component
public class UnconfiguredCloudBackupStorageProvider implements CloudBackupStorageProvider {
    private final String providerName;

    public UnconfiguredCloudBackupStorageProvider(
            @Value("${app.backup.cloud-provider:unconfigured}") String providerName) {
        this.providerName = providerName == null || providerName.isBlank() ? "unconfigured" : providerName.trim();
    }

    @Override
    public String providerName() {
        return providerName;
    }

    @Override
    public boolean isConfigured() {
        return false;
    }

    @Override
    public String putCiphertext(String ownerId, String backupId, byte[] encryptedEnvelopeBytes) {
        throw new CloudBackupBlockedException(
                "CLOUD_BACKUP_PROVIDER_NOT_CONFIGURED",
                "Live cloud backup upload is BLOCKED: no external cloud storage provider or credentials are configured "
                        + "(app.backup.cloud-provider=" + providerName + "). Encrypted backups remain saved locally.");
    }

    @Override
    public byte[] getCiphertext(String ownerId, String objectKey) {
        throw new CloudBackupBlockedException(
                "CLOUD_BACKUP_PROVIDER_NOT_CONFIGURED",
                "Live cloud backup download is BLOCKED: no external cloud storage provider is configured.");
    }

    @Override
    public void deleteCiphertext(String ownerId, String objectKey) {
        throw new CloudBackupBlockedException(
                "CLOUD_BACKUP_PROVIDER_NOT_CONFIGURED",
                "Live cloud backup deletion is BLOCKED: no external cloud storage provider is configured.");
    }
}
