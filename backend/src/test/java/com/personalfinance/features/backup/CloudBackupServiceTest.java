package com.personalfinance.features.backup;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.backup.dto.CloudBackupDtos.CloudBackupRecordResponse;
import com.personalfinance.features.backup.entity.CloudBackupRecordEntity;
import com.personalfinance.features.backup.provider.CloudBackupStorageProvider;
import com.personalfinance.features.backup.provider.UnconfiguredCloudBackupStorageProvider;
import com.personalfinance.features.backup.repository.CloudBackupRecordRepository;
import com.personalfinance.features.backup.service.CloudBackupService;
import org.junit.jupiter.api.Test;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

class CloudBackupServiceTest {
    private final CloudBackupRecordRepository repository = mock(CloudBackupRecordRepository.class);
    private final ObjectMapper mapper = new ObjectMapper();

    private static byte[] sampleV2Envelope() {
        String json = """
                {
                  "format": "personal-finance-encrypted-backup",
                  "version": 2,
                  "contentType": "application/json",
                  "cipher": "AES-256-GCM",
                  "wrappedDek": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
                  "dekNonce": "AAAAAAAAAAAAAAAA",
                  "dekTag": "AAAAAAAAAAAAAAAAAAAAAA==",
                  "nonce": "AAAAAAAAAAAAAAAA",
                  "ciphertext": "BBBBBBBB",
                  "tag": "AAAAAAAAAAAAAAAAAAAAAA=="
                }
                """;
        return json.getBytes(StandardCharsets.UTF_8);
    }

    @Test
    void rejectsPlaintextBackupBeforeTouchingCloudProvider() {
        CloudBackupStorageProvider provider = mock(CloudBackupStorageProvider.class);
        CloudBackupService service = new CloudBackupService(
                repository, provider, mapper, 1024 * 1024, 10 * 1024 * 1024, 90);

        byte[] plaintext = "{\"accounts\":[],\"transactions\":[]}".getBytes(StandardCharsets.UTF_8);
        assertThatThrownBy(() -> service.uploadEncryptedBackup("u1", 19, "k1", plaintext))
                .isInstanceOf(IllegalArgumentException.class)
                .hasMessageContaining("Plaintext");
        verifyNoInteractions(provider);
    }

    @Test
    void unconfiguredProviderMarksUploadBlockedWithoutFakingUpload() {
        when(repository.findByOwnerIdAndIdempotencyKeyAndDeletedAtIsNull("u1", "k1"))
                .thenReturn(Optional.empty());
        when(repository.findAllByOwnerIdAndDeletedAtIsNullOrderByCreatedAtDesc("u1"))
                .thenReturn(List.of());
        when(repository.saveAndFlush(any(CloudBackupRecordEntity.class))).thenAnswer(inv -> inv.getArgument(0));

        CloudBackupService service = new CloudBackupService(
                repository, new UnconfiguredCloudBackupStorageProvider("unconfigured"),
                mapper, 1024 * 1024, 10 * 1024 * 1024, 90);

        CloudBackupRecordResponse response = service.uploadEncryptedBackup("u1", 19, "k1", sampleV2Envelope());
        assertThat(response.uploadStatus()).isEqualTo("blocked");
        assertThat(response.errorCode()).isEqualTo("CLOUD_BACKUP_PROVIDER_NOT_CONFIGURED");
        assertThat(response.formatVersion()).isEqualTo(2);
    }

    @Test
    void verifiesSha256IntegrityOnDownloadAndEnforcesOwnerIsolation() throws Exception {
        byte[] envelope = sampleV2Envelope();
        String expectedSha = HexFormat.of().formatHex(
                MessageDigest.getInstance("SHA-256").digest(envelope));

        CloudBackupStorageProvider provider = mock(CloudBackupStorageProvider.class);
        when(provider.isConfigured()).thenReturn(true);
        when(provider.providerName()).thenReturn("mock-s3");
        when(provider.putCiphertext(any(), any(), any())).thenReturn("u1/b1.pfbackup");
        when(provider.getCiphertext("u1", "u1/b1.pfbackup")).thenReturn(envelope);

        CloudBackupRecordEntity entity = new CloudBackupRecordEntity(
                "b1", "u1", "mock-s3", "u1/b1.pfbackup", 2, "AES-256-GCM",
                19, expectedSha, envelope.length, "uploaded", "k1", null);
        when(repository.findByIdAndOwnerIdAndDeletedAtIsNull("b1", "u1")).thenReturn(Optional.of(entity));
        when(repository.findByIdAndOwnerIdAndDeletedAtIsNull("b1", "u2")).thenReturn(Optional.empty());

        CloudBackupService service = new CloudBackupService(
                repository, provider, mapper, 1024 * 1024, 10 * 1024 * 1024, 90);

        assertThat(service.downloadCiphertext("u1", "b1")).isEqualTo(envelope);
        assertThatThrownBy(() -> service.get("u2", "b1"))
                .isInstanceOf(ResourceNotFoundException.class);

        // Tampered download fails integrity check
        byte[] tampered = envelope.clone();
        tampered[0] = ' ';
        when(provider.getCiphertext("u1", "u1/b1.pfbackup")).thenReturn(tampered);
        assertThatThrownBy(() -> service.downloadCiphertext("u1", "b1"))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("SHA-256 integrity");
    }
}
