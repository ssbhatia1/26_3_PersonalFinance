package com.personalfinance.features.receiptocr.entity;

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
@Table(name = "receipt_ocr_records")
public class ReceiptOcrRecordEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;

    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;

    @Column(name = "attachment_id", nullable = false, length = 128, updatable = false)
    private String attachmentId;

    @Column(name = "account_id", length = 128)
    private String accountId;

    @Column(name = "confirmed_transaction_id", length = 128)
    private String confirmedTransactionId;

    @Column(name = "provider_name", nullable = false, length = 64)
    private String providerName;

    @Column(name = "ocr_status", nullable = false, length = 24)
    private String ocrStatus;

    @Column(name = "review_status", nullable = false, length = 24)
    private String reviewStatus;

    @Column(name = "raw_ocr_text", columnDefinition = "TEXT")
    private String rawOcrText;

    @Column(name = "raw_provider_payload_json", columnDefinition = "TEXT")
    private String rawProviderPayloadJson;

    @Column(name = "merchant_name", length = 200)
    private String merchantName;

    @Column(name = "receipt_date_time", length = 64)
    private String receiptDateTime;

    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "currency_code", length = 3, columnDefinition = "char(3)")
    private String currencyCode;

    @Column(name = "total_amount_minor")
    private Long totalAmountMinor;

    @Column(name = "subtotal_amount_minor")
    private Long subtotalAmountMinor;

    @Column(name = "tax_amount_minor")
    private Long taxAmountMinor;

    @Column(name = "discount_amount_minor")
    private Long discountAmountMinor;

    @Column(name = "payment_method", length = 80)
    private String paymentMethod;

    @Column(name = "line_items_json", columnDefinition = "TEXT")
    private String lineItemsJson;

    @Column(name = "field_confidence_json", columnDefinition = "TEXT")
    private String fieldConfidenceJson;

    @Column(name = "warnings_json", columnDefinition = "TEXT")
    private String warningsJson;

    @Column(name = "error_code", length = 80)
    private String errorCode;

    @Column(name = "error_message", length = 1000)
    private String errorMessage;

    @Column(name = "retry_count", nullable = false)
    private int retryCount;

    @Column(name = "idempotency_key", length = 160)
    private String idempotencyKey;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;

    @Column(name = "processed_at")
    private Instant processedAt;

    @Column(name = "confirmed_at")
    private Instant confirmedAt;

    protected ReceiptOcrRecordEntity() { }

    public ReceiptOcrRecordEntity(
            String id,
            String ownerId,
            String attachmentId,
            String accountId,
            String providerName,
            String idempotencyKey) {
        this.id = id;
        this.ownerId = ownerId;
        this.attachmentId = attachmentId;
        this.accountId = accountId;
        this.providerName = providerName;
        this.ocrStatus = "pending";
        this.reviewStatus = "unreviewed";
        this.retryCount = 0;
        this.idempotencyKey = idempotencyKey;
    }

    public void markProcessing(String providerName) {
        this.providerName = providerName;
        this.ocrStatus = "processing";
        this.errorCode = null;
        this.errorMessage = null;
    }

    public void markBlocked(String providerName, String errorCode, String errorMessage) {
        this.providerName = providerName;
        this.ocrStatus = "blocked";
        this.errorCode = errorCode;
        this.errorMessage = truncate(errorMessage, 1000);
        this.processedAt = Instant.now();
    }

    public void markFailed(String providerName, String errorCode, String errorMessage) {
        this.providerName = providerName;
        this.ocrStatus = "failed";
        this.errorCode = errorCode;
        this.errorMessage = truncate(errorMessage, 1000);
        this.processedAt = Instant.now();
    }

    public void applyExtraction(
            String providerName,
            String rawOcrText,
            String rawProviderPayloadJson,
            String merchantName,
            String receiptDateTime,
            String currencyCode,
            Long totalAmountMinor,
            Long subtotalAmountMinor,
            Long taxAmountMinor,
            Long discountAmountMinor,
            String paymentMethod,
            String lineItemsJson,
            String fieldConfidenceJson,
            String warningsJson) {
        this.providerName = providerName;
        this.ocrStatus = "completed";
        this.rawOcrText = rawOcrText;
        this.rawProviderPayloadJson = rawProviderPayloadJson;
        this.merchantName = truncate(merchantName, 200);
        this.receiptDateTime = truncate(receiptDateTime, 64);
        this.currencyCode = currencyCode;
        this.totalAmountMinor = totalAmountMinor;
        this.subtotalAmountMinor = subtotalAmountMinor;
        this.taxAmountMinor = taxAmountMinor;
        this.discountAmountMinor = discountAmountMinor;
        this.paymentMethod = truncate(paymentMethod, 80);
        this.lineItemsJson = lineItemsJson;
        this.fieldConfidenceJson = fieldConfidenceJson;
        this.warningsJson = warningsJson;
        this.errorCode = null;
        this.errorMessage = null;
        this.processedAt = Instant.now();
    }

    public void applyUserReview(
            String accountId,
            String merchantName,
            String receiptDateTime,
            String currencyCode,
            Long totalAmountMinor,
            Long subtotalAmountMinor,
            Long taxAmountMinor,
            Long discountAmountMinor,
            String paymentMethod,
            String lineItemsJson,
            String reviewStatus) {
        if (accountId != null) {
            this.accountId = accountId;
        }
        this.merchantName = truncate(merchantName, 200);
        this.receiptDateTime = truncate(receiptDateTime, 64);
        this.currencyCode = currencyCode;
        this.totalAmountMinor = totalAmountMinor;
        this.subtotalAmountMinor = subtotalAmountMinor;
        this.taxAmountMinor = taxAmountMinor;
        this.discountAmountMinor = discountAmountMinor;
        this.paymentMethod = truncate(paymentMethod, 80);
        if (lineItemsJson != null) {
            this.lineItemsJson = lineItemsJson;
        }
        this.reviewStatus = reviewStatus;
    }

    public void prepareRetry() {
        this.retryCount++;
        this.ocrStatus = "pending";
        this.errorCode = null;
        this.errorMessage = null;
    }

    public void markConfirmed(String accountId, String transactionId) {
        this.accountId = accountId;
        this.confirmedTransactionId = transactionId;
        this.reviewStatus = "confirmed";
        this.confirmedAt = Instant.now();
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

    private static String truncate(String value, int maxLen) {
        if (value == null) return null;
        return value.length() > maxLen ? value.substring(0, maxLen) : value;
    }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getAttachmentId() { return attachmentId; }
    public String getAccountId() { return accountId; }
    public String getConfirmedTransactionId() { return confirmedTransactionId; }
    public String getProviderName() { return providerName; }
    public String getOcrStatus() { return ocrStatus; }
    public String getReviewStatus() { return reviewStatus; }
    public String getRawOcrText() { return rawOcrText; }
    public String getRawProviderPayloadJson() { return rawProviderPayloadJson; }
    public String getMerchantName() { return merchantName; }
    public String getReceiptDateTime() { return receiptDateTime; }
    public String getCurrencyCode() { return currencyCode; }
    public Long getTotalAmountMinor() { return totalAmountMinor; }
    public Long getSubtotalAmountMinor() { return subtotalAmountMinor; }
    public Long getTaxAmountMinor() { return taxAmountMinor; }
    public Long getDiscountAmountMinor() { return discountAmountMinor; }
    public String getPaymentMethod() { return paymentMethod; }
    public String getLineItemsJson() { return lineItemsJson; }
    public String getFieldConfidenceJson() { return fieldConfidenceJson; }
    public String getWarningsJson() { return warningsJson; }
    public String getErrorCode() { return errorCode; }
    public String getErrorMessage() { return errorMessage; }
    public int getRetryCount() { return retryCount; }
    public String getIdempotencyKey() { return idempotencyKey; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getUpdatedAt() { return updatedAt; }
    public Instant getProcessedAt() { return processedAt; }
    public Instant getConfirmedAt() { return confirmedAt; }
}
