package com.personalfinance.features.backup.provider;

/**
 * Provider-independent contract for encrypted cloud backup object storage.
 * Receives ONLY verified encrypted envelopes (never plaintext or passphrases).
 */
public interface CloudBackupStorageProvider {
    String providerName();
    boolean isConfigured();
    String putCiphertext(String ownerId, String backupId, byte[] encryptedEnvelopeBytes);
    byte[] getCiphertext(String ownerId, String objectKey);
    void deleteCiphertext(String ownerId, String objectKey);
}
