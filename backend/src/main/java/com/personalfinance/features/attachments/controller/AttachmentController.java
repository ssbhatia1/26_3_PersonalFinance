package com.personalfinance.features.attachments.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.attachments.dto.AttachmentResponse;
import com.personalfinance.features.attachments.service.AttachmentService;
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
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;

import java.nio.charset.StandardCharsets;
import java.util.List;

@RestController
@RequestMapping("/api/v1/attachments")
@SecurityRequirement(name = "bearerAuth")
public class AttachmentController {
    private final AttachmentService service;
    private final CurrentUserContext currentUser;

    public AttachmentController(AttachmentService service, CurrentUserContext currentUser) {
        this.service = service;
        this.currentUser = currentUser;
    }

    @PostMapping(consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<ApiResponse<AttachmentResponse>> upload(
            @RequestParam(value = "transactionId", required = false) String transactionId,
            @RequestParam(value = "accountId", required = false) String accountId,
            @RequestParam("file") MultipartFile file) {
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse.ok(
                "Attachment uploaded",
                service.upload(currentUser.requireCurrentPrincipalName(), transactionId, accountId, file)));
    }

    @GetMapping
    public ApiResponse<List<AttachmentResponse>> list() {
        return ApiResponse.ok("Attachments loaded", service.list(currentUser.requireCurrentPrincipalName()));
    }

    @GetMapping("/{id}/content")
    public ResponseEntity<byte[]> download(@PathVariable String id) {
        AttachmentService.AttachmentContent attachment =
                service.download(currentUser.requireCurrentPrincipalName(), id);
        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType(attachment.metadata().contentType()))
                .contentLength(attachment.content().length)
                .cacheControl(CacheControl.noStore())
                .header("X-Content-Type-Options", "nosniff")
                .header(HttpHeaders.CONTENT_DISPOSITION, ContentDisposition.attachment()
                        .filename(attachment.metadata().fileName(), StandardCharsets.UTF_8)
                        .build().toString())
                .body(attachment.content());
    }

    @DeleteMapping("/{id}")
    public ApiResponse<Void> delete(@PathVariable String id) {
        service.delete(currentUser.requireCurrentPrincipalName(), id);
        return ApiResponse.ok("Attachment deleted", null);
    }
}
