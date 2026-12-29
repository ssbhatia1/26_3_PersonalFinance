package com.personalfinance.features.receiptocr.service;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.attachments.dto.AttachmentResponse;
import com.personalfinance.features.attachments.service.AttachmentService;
import com.personalfinance.features.receiptocr.dto.ReceiptOcrDtos.ConfirmReceiptOcrRequest;
import com.personalfinance.features.receiptocr.dto.ReceiptOcrDtos.ReceiptOcrProviderStatusResponse;
import com.personalfinance.features.receiptocr.dto.ReceiptOcrDtos.ReceiptOcrRecordResponse;
import com.personalfinance.features.receiptocr.dto.ReceiptOcrDtos.ReviewReceiptOcrRequest;
import com.personalfinance.features.receiptocr.entity.ReceiptOcrRecordEntity;
import com.personalfinance.features.receiptocr.provider.OcrProviderBlockedException;
import com.personalfinance.features.receiptocr.provider.OcrProviderResult;
import com.personalfinance.features.receiptocr.provider.ReceiptOcrProvider;
import com.personalfinance.features.receiptocr.repository.ReceiptOcrRecordRepository;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.dto.TransactionResponse;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.service.TransactionService;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.multipart.MultipartFile;

import java.time.Instant;
import java.time.ZoneId;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.Executor;

@Service
public class ReceiptOcrService {
    private final ReceiptOcrRecordRepository repository;
    private final AttachmentService attachmentService;
    private final AccountRepository accountRepository;
    private final TransactionService transactionService;
    private final ReceiptOcrProvider ocrProvider;
    private final ReceiptFieldNormalizer normalizer;
    private final Executor ocrExecutor;
    private final long maxSizeBytes;

    public ReceiptOcrService(
            ReceiptOcrRecordRepository repository,
            AttachmentService attachmentService,
            AccountRepository accountRepository,
            TransactionService transactionService,
            ReceiptOcrProvider ocrProvider,
            ReceiptFieldNormalizer normalizer,
            @Qualifier("receiptOcrExecutor") Executor ocrExecutor,
            @Value("${app.ocr.max-size-bytes:10485760}") long maxSizeBytes) {
        this.repository = repository;
        this.attachmentService = attachmentService;
        this.accountRepository = accountRepository;
        this.transactionService = transactionService;
        this.ocrProvider = ocrProvider;
        this.normalizer = normalizer;
        this.ocrExecutor = ocrExecutor;
        this.maxSizeBytes = maxSizeBytes > 0 ? maxSizeBytes : 10485760L;
    }

    @Transactional(readOnly = true)
    public ReceiptOcrProviderStatusResponse providerStatus() {
        boolean configured = ocrProvider.isConfigured();
        return new ReceiptOcrProviderStatusResponse(
                ocrProvider.providerName(),
                configured,
                configured ? "ready" : "blocked",
                ocrProvider.supportedContentTypes(),
                maxSizeBytes,
                configured
                        ? "OCR provider '" + ocrProvider.providerName() + "' is active."
                        : "Live OCR processing is BLOCKED: no external OCR provider or API key is configured. "
                        + "Receipts can still be attached, reviewed manually, and converted to transactions.");
    }

    @Transactional
    public ReceiptOcrRecordResponse registerFromUpload(
            String ownerId,
            String accountId,
            String idempotencyKey,
            MultipartFile file) {
        if (accountId == null || accountId.isBlank()) {
            throw new IllegalArgumentException("accountId is required when registering a receipt before transaction creation.");
        }
        AttachmentResponse attachment = attachmentService.upload(ownerId, null, accountId, file);
        return createOrReuseRecord(ownerId, attachment.id(), accountId, attachment.contentType(), idempotencyKey);
    }

    @Transactional
    public ReceiptOcrRecordResponse registerFromAttachment(
            String ownerId,
            String attachmentId,
            String accountId,
            String idempotencyKey) {
        AttachmentService.AttachmentContent attachment = attachmentService.download(ownerId, attachmentId);
        String resolvedAccountId = accountId != null && !accountId.isBlank()
                ? accountId
                : attachment.metadata().accountId();
        if (resolvedAccountId != null) {
            accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull(resolvedAccountId, ownerId)
                    .orElseThrow(() -> new ResourceNotFoundException("Account not found."));
        }
        return createOrReuseRecord(
                ownerId,
                attachment.metadata().id(),
                resolvedAccountId,
                attachment.metadata().contentType(),
                idempotencyKey);
    }

    private ReceiptOcrRecordResponse createOrReuseRecord(
            String ownerId,
            String attachmentId,
            String accountId,
            String contentType,
            String idempotencyKey) {
        if (!ocrProvider.supportedContentTypes().contains(contentType)) {
            throw new IllegalArgumentException("Unsupported receipt content type for OCR: " + contentType);
        }
        Optional<ReceiptOcrRecordEntity> existing = repository.findByOwnerIdAndAttachmentId(ownerId, attachmentId);
        if (existing.isPresent()) {
            return toResponse(existing.get());
        }

        ReceiptOcrRecordEntity record = new ReceiptOcrRecordEntity(
                UUID.randomUUID().toString(),
                ownerId,
                attachmentId,
                accountId,
                ocrProvider.providerName(),
                idempotencyKey == null || idempotencyKey.isBlank() ? null : idempotencyKey.trim());
        ReceiptOcrRecordEntity saved = repository.saveAndFlush(record);
        return processOrDispatch(ownerId, saved);
    }

    @Transactional(readOnly = true)
    public List<ReceiptOcrRecordResponse> list(String ownerId) {
        return repository.findAllByOwnerIdOrderByCreatedAtDesc(ownerId).stream()
                .map(ReceiptOcrService::toResponse)
                .toList();
    }

    @Transactional(readOnly = true)
    public ReceiptOcrRecordResponse get(String ownerId, String id) {
        return toResponse(findOwned(ownerId, id));
    }

    @Transactional
    public ReceiptOcrRecordResponse retry(String ownerId, String id) {
        ReceiptOcrRecordEntity entity = findOwned(ownerId, id);
        if ("confirmed".equals(entity.getReviewStatus()) || entity.getConfirmedTransactionId() != null) {
            throw new ConflictException("Cannot re-process a receipt that has already been confirmed into a transaction.");
        }
        entity.prepareRetry();
        repository.saveAndFlush(entity);
        return processOrDispatch(ownerId, entity);
    }

    @Transactional
    public ReceiptOcrRecordResponse processSynchronously(String ownerId, String id) {
        ReceiptOcrRecordEntity entity = findOwned(ownerId, id);
        executeExtraction(ownerId, entity);
        return toResponse(repository.saveAndFlush(entity));
    }

    private ReceiptOcrRecordResponse processOrDispatch(String ownerId, ReceiptOcrRecordEntity entity) {
        if (ocrExecutor == null) {
            executeExtraction(ownerId, entity);
            return toResponse(repository.saveAndFlush(entity));
        }
        entity.markProcessing(ocrProvider.providerName());
        ReceiptOcrRecordEntity saved = repository.saveAndFlush(entity);
        String recordId = saved.getId();
        ocrExecutor.execute(() -> runAsyncExtraction(ownerId, recordId));
        return toResponse(saved);
    }

    protected void runAsyncExtraction(String ownerId, String recordId) {
        repository.findByIdAndOwnerId(recordId, ownerId).ifPresent(entity -> {
            executeExtraction(ownerId, entity);
            repository.saveAndFlush(entity);
        });
    }

    private void executeExtraction(String ownerId, ReceiptOcrRecordEntity entity) {
        if (!"processing".equals(entity.getOcrStatus())) {
            entity.markProcessing(ocrProvider.providerName());
        }
        try {
            AttachmentService.AttachmentContent content = attachmentService.download(ownerId, entity.getAttachmentId());
            if (!ocrProvider.supportedContentTypes().contains(content.metadata().contentType())) {
                entity.markFailed(ocrProvider.providerName(), "UNSUPPORTED_FILE_TYPE",
                        "Content type is not supported for receipt OCR: " + content.metadata().contentType());
                return;
            }
            if (content.content().length == 0 || content.content().length > maxSizeBytes) {
                entity.markFailed(ocrProvider.providerName(), "INVALID_FILE_SIZE",
                        "Receipt file size is empty or exceeds maximum permitted OCR limit.");
                return;
            }
            OcrProviderResult raw = ocrProvider.extractText(
                    content.metadata().fileName(),
                    content.metadata().contentType(),
                    content.content());
            ReceiptFieldNormalizer.NormalizedReceiptResult normalized = normalizer.normalize(raw.rawText());
            entity.applyExtraction(
                    raw.providerName(),
                    raw.rawText(),
                    raw.rawPayloadJson(),
                    normalized.merchantName(),
                    normalized.receiptDateTime(),
                    normalized.currencyCode(),
                    normalized.totalAmountMinor(),
                    normalized.subtotalAmountMinor(),
                    normalized.taxAmountMinor(),
                    normalized.discountAmountMinor(),
                    normalized.paymentMethod(),
                    normalized.lineItemsJson(),
                    normalized.fieldConfidenceJson(),
                    normalized.warningsJson());
        } catch (OcrProviderBlockedException blocked) {
            entity.markBlocked(ocrProvider.providerName(), blocked.getErrorCode(), blocked.getMessage());
        } catch (IllegalArgumentException badInput) {
            entity.markFailed(ocrProvider.providerName(), "OCR_INPUT_INVALID", badInput.getMessage());
        } catch (RuntimeException ex) {
            entity.markFailed(ocrProvider.providerName(), "OCR_PROCESSING_ERROR", ex.getMessage());
        }
    }

    @Transactional
    public ReceiptOcrRecordResponse review(String ownerId, String id, ReviewReceiptOcrRequest request) {
        ReceiptOcrRecordEntity entity = findOwned(ownerId, id);
        if ("confirmed".equals(entity.getReviewStatus()) || entity.getConfirmedTransactionId() != null) {
            throw new ConflictException("Confirmed receipts cannot be modified.");
        }
        if (request.accountId() != null && !request.accountId().isBlank()) {
            accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull(request.accountId(), ownerId)
                    .orElseThrow(() -> new ResourceNotFoundException("Account not found."));
        }
        entity.applyUserReview(
                trimToNull(request.accountId()),
                trimToNull(request.merchantName()),
                trimToNull(request.receiptDateTime()),
                trimToNull(request.currencyCode()),
                request.totalAmountMinor(),
                request.subtotalAmountMinor(),
                request.taxAmountMinor(),
                request.discountAmountMinor(),
                trimToNull(request.paymentMethod()),
                request.lineItemsJson(),
                request.reject() ? "rejected" : "edited");
        return toResponse(repository.saveAndFlush(entity));
    }

    /**
     * Explicit user-confirmed creation of a canonical expense transaction from reviewed receipt fields.
     * Enforces one-time confirmation to prevent duplicate transactions.
     */
    @Transactional
    public ReceiptOcrRecordResponse confirmAndCreateTransaction(
            String ownerId,
            String id,
            ConfirmReceiptOcrRequest request) {
        ReceiptOcrRecordEntity entity = findOwned(ownerId, id);
        if ("confirmed".equals(entity.getReviewStatus()) || entity.getConfirmedTransactionId() != null) {
            throw new ConflictException("This receipt has already been confirmed into a transaction.");
        }
        if ("rejected".equals(entity.getReviewStatus())) {
            throw new ConflictException("Rejected receipts cannot be confirmed into a transaction.");
        }
        ZoneId zoneId;
        try {
            zoneId = ZoneId.of(request.timezoneId());
        } catch (RuntimeException ex) {
            throw new IllegalArgumentException("Invalid timezoneId: " + request.timezoneId());
        }

        Instant occurredAtUtc = request.localDate().atStartOfDay(zoneId).toInstant();
        String txId = UUID.randomUUID().toString();
        String description = trimToNull(request.description());
        if (description == null) {
            description = trimToNull(request.merchantName());
        }
        if (description == null) {
            description = "Receipt Expense";
        }

        TransactionResponse created = transactionService.createWithId(
                ownerId,
                txId,
                new CreateTransactionRequest(
                        TransactionType.EXPENSE,
                        request.accountId(),
                        null,
                        trimToNull(request.categoryId()),
                        request.amountMinor(),
                        request.currencyCode().toUpperCase(),
                        occurredAtUtc,
                        request.localDate(),
                        request.timezoneId(),
                        description,
                        trimToNull(request.merchantName()),
                        trimToNull(request.paymentMethod()),
                        "OCR:" + entity.getId(),
                        TransactionStatus.COMPLETED,
                        trimToNull(request.notes())));

        entity.markConfirmed(request.accountId(), created.id());
        return toResponse(repository.saveAndFlush(entity));
    }

    private ReceiptOcrRecordEntity findOwned(String ownerId, String id) {
        return repository.findByIdAndOwnerId(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Receipt OCR record not found."));
    }

    private static String trimToNull(String value) {
        if (value == null) return null;
        String t = value.trim();
        return t.isEmpty() ? null : t;
    }

    private static ReceiptOcrRecordResponse toResponse(ReceiptOcrRecordEntity e) {
        return new ReceiptOcrRecordResponse(
                e.getId(),
                e.getAttachmentId(),
                e.getAccountId(),
                e.getConfirmedTransactionId(),
                e.getProviderName(),
                e.getOcrStatus(),
                e.getReviewStatus(),
                e.getRawOcrText(),
                e.getRawProviderPayloadJson(),
                e.getMerchantName(),
                e.getReceiptDateTime(),
                e.getCurrencyCode(),
                e.getTotalAmountMinor(),
                e.getSubtotalAmountMinor(),
                e.getTaxAmountMinor(),
                e.getDiscountAmountMinor(),
                e.getPaymentMethod(),
                e.getLineItemsJson(),
                e.getFieldConfidenceJson(),
                e.getWarningsJson(),
                e.getErrorCode(),
                e.getErrorMessage(),
                e.getRetryCount(),
                e.getCreatedAt(),
                e.getUpdatedAt(),
                e.getProcessedAt(),
                e.getConfirmedAt());
    }
}
