package com.personalfinance.features.receiptocr.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.receiptocr.dto.ReceiptOcrDtos.ConfirmReceiptOcrRequest;
import com.personalfinance.features.receiptocr.dto.ReceiptOcrDtos.ReceiptOcrProviderStatusResponse;
import com.personalfinance.features.receiptocr.dto.ReceiptOcrDtos.ReceiptOcrRecordResponse;
import com.personalfinance.features.receiptocr.dto.ReceiptOcrDtos.RegisterFromAttachmentRequest;
import com.personalfinance.features.receiptocr.dto.ReceiptOcrDtos.ReviewReceiptOcrRequest;
import com.personalfinance.features.receiptocr.service.ReceiptOcrService;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;

import java.util.List;

@RestController
@RequestMapping("/api/v1/receipt-ocr")
@SecurityRequirement(name = "bearerAuth")
public class ReceiptOcrController {
    private final ReceiptOcrService service;
    private final CurrentUserContext currentUserContext;

    public ReceiptOcrController(ReceiptOcrService service, CurrentUserContext currentUserContext) {
        this.service = service;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping("/provider-status")
    public ApiResponse<ReceiptOcrProviderStatusResponse> providerStatus() {
        return ApiResponse.ok("OCR provider status retrieved", service.providerStatus());
    }

    @PostMapping(value = "/register", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<ApiResponse<ReceiptOcrRecordResponse>> registerUpload(
            @RequestParam("accountId") String accountId,
            @RequestParam("file") MultipartFile file,
            @RequestHeader(value = "Idempotency-Key", required = false) String idempotencyKey) {
        ReceiptOcrRecordResponse response = service.registerFromUpload(
                currentUserContext.requireCurrentPrincipalName(), accountId, idempotencyKey, file);
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(ApiResponse.ok("Receipt registered for OCR", response));
    }

    @PostMapping("/from-attachment")
    public ResponseEntity<ApiResponse<ReceiptOcrRecordResponse>> registerFromAttachment(
            @Valid @RequestBody RegisterFromAttachmentRequest request) {
        ReceiptOcrRecordResponse response = service.registerFromAttachment(
                currentUserContext.requireCurrentPrincipalName(),
                request.attachmentId(),
                request.accountId(),
                request.idempotencyKey());
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(ApiResponse.ok("Receipt registered from attachment", response));
    }

    @GetMapping
    public ApiResponse<List<ReceiptOcrRecordResponse>> list() {
        return ApiResponse.ok(
                "Receipt OCR records loaded",
                service.list(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/{id}")
    public ApiResponse<ReceiptOcrRecordResponse> get(@PathVariable String id) {
        return ApiResponse.ok(
                "Receipt OCR record loaded",
                service.get(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @PostMapping("/{id}/retry")
    public ApiResponse<ReceiptOcrRecordResponse> retry(@PathVariable String id) {
        return ApiResponse.ok(
                "Receipt OCR retry scheduled",
                service.retry(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @PutMapping("/{id}/review")
    public ApiResponse<ReceiptOcrRecordResponse> review(
            @PathVariable String id,
            @Valid @RequestBody ReviewReceiptOcrRequest request) {
        return ApiResponse.ok(
                "Receipt fields updated",
                service.review(currentUserContext.requireCurrentPrincipalName(), id, request));
    }

    @PostMapping("/{id}/confirm")
    public ApiResponse<ReceiptOcrRecordResponse> confirm(
            @PathVariable String id,
            @Valid @RequestBody ConfirmReceiptOcrRequest request) {
        return ApiResponse.ok(
                "Receipt confirmed and transaction created",
                service.confirmAndCreateTransaction(currentUserContext.requireCurrentPrincipalName(), id, request));
    }
}
