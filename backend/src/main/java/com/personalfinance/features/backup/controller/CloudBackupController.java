package com.personalfinance.features.backup.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.backup.dto.CloudBackupDtos.CloudBackupProviderStatusResponse;
import com.personalfinance.features.backup.dto.CloudBackupDtos.CloudBackupRecordResponse;
import com.personalfinance.features.backup.service.CloudBackupService;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import org.springframework.http.CacheControl;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.List;

@RestController
@RequestMapping("/api/v1/cloud-backups")
@SecurityRequirement(name = "bearerAuth")
public class CloudBackupController {
    private final CloudBackupService service;
    private final CurrentUserContext currentUserContext;

    public CloudBackupController(CloudBackupService service, CurrentUserContext currentUserContext) {
        this.service = service;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping("/provider-status")
    public ApiResponse<CloudBackupProviderStatusResponse> providerStatus() {
        return ApiResponse.ok("Cloud backup provider status retrieved", service.providerStatus());
    }

    @PostMapping(consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<ApiResponse<CloudBackupRecordResponse>> upload(
            @RequestParam("schemaVersion") int schemaVersion,
            @RequestParam("file") MultipartFile file,
            @RequestHeader(value = "Idempotency-Key", required = false) String idempotencyKey) {
        byte[] bytes;
        try {
            bytes = file.getBytes();
        } catch (IOException ex) {
            throw new IllegalArgumentException("Encrypted backup file could not be read.", ex);
        }
        CloudBackupRecordResponse response = service.uploadEncryptedBackup(
                currentUserContext.requireCurrentPrincipalName(), schemaVersion, idempotencyKey, bytes);
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(ApiResponse.ok("Encrypted backup processed", response));
    }

    @GetMapping
    public ApiResponse<List<CloudBackupRecordResponse>> list() {
        return ApiResponse.ok("Cloud backups listed", service.list(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/{id}")
    public ApiResponse<CloudBackupRecordResponse> get(@PathVariable String id) {
        return ApiResponse.ok("Cloud backup metadata loaded", service.get(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @GetMapping("/{id}/download")
    public ResponseEntity<byte[]> download(@PathVariable String id) {
        byte[] bytes = service.downloadCiphertext(currentUserContext.requireCurrentPrincipalName(), id);
        return ResponseEntity.ok()
                .contentType(MediaType.APPLICATION_OCTET_STREAM)
                .contentLength(bytes.length)
                .cacheControl(CacheControl.noStore())
                .header(HttpHeaders.CONTENT_DISPOSITION, ContentDisposition.attachment()
                        .filename("backup-" + id + ".pfbackup", StandardCharsets.UTF_8)
                        .build().toString())
                .body(bytes);
    }

    @DeleteMapping("/{id}")
    public ApiResponse<Void> delete(@PathVariable String id) {
        service.deleteBackup(currentUserContext.requireCurrentPrincipalName(), id);
        return ApiResponse.ok("Cloud backup deleted", null);
    }
}
