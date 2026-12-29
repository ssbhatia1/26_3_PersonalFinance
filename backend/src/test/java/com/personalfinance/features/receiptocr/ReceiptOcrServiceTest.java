package com.personalfinance.features.receiptocr;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.attachments.dto.AttachmentResponse;
import com.personalfinance.features.attachments.service.AttachmentService;
import com.personalfinance.features.receiptocr.dto.ReceiptOcrDtos.ConfirmReceiptOcrRequest;
import com.personalfinance.features.receiptocr.dto.ReceiptOcrDtos.ReceiptOcrRecordResponse;
import com.personalfinance.features.receiptocr.dto.ReceiptOcrDtos.ReviewReceiptOcrRequest;
import com.personalfinance.features.receiptocr.entity.ReceiptOcrRecordEntity;
import com.personalfinance.features.receiptocr.provider.OcrProviderResult;
import com.personalfinance.features.receiptocr.provider.ReceiptOcrProvider;
import com.personalfinance.features.receiptocr.provider.UnconfiguredReceiptOcrProvider;
import com.personalfinance.features.receiptocr.repository.ReceiptOcrRecordRepository;
import com.personalfinance.features.receiptocr.service.ReceiptFieldNormalizer;
import com.personalfinance.features.receiptocr.service.ReceiptOcrService;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.dto.TransactionResponse;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.service.TransactionService;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockMultipartFile;

import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class ReceiptOcrServiceTest {

    private final ReceiptOcrRecordRepository repository = mock(ReceiptOcrRecordRepository.class);
    private final AttachmentService attachmentService = mock(AttachmentService.class);
    private final AccountRepository accountRepository = mock(AccountRepository.class);
    private final TransactionService transactionService = mock(TransactionService.class);
    private final ReceiptFieldNormalizer normalizer = new ReceiptFieldNormalizer(new ObjectMapper());

    @Test
    void normalizesSyntheticReceiptWithTaxArithmeticAndWarnings() {
        String sampleReceipt = """
                FRESH MART GROCERS
                Date: 04/05/2026
                Milk 2 x 40.00 80.00
                Bread 1 x 50.00 50.00
                Subtotal: ₹130.00
                GST Tax: ₹10.00
                Discount: ₹5.00
                Grand Total: ₹135.00
                Paid via UPI
                """;

        var result = normalizer.normalize(sampleReceipt);
        assertThat(result.merchantName()).isEqualTo("FRESH MART GROCERS");
        assertThat(result.currencyCode()).isEqualTo("INR");
        assertThat(result.subtotalAmountMinor()).isEqualTo(13000L);
        assertThat(result.taxAmountMinor()).isEqualTo(1000L);
        assertThat(result.discountAmountMinor()).isEqualTo(500L);
        assertThat(result.totalAmountMinor()).isEqualTo(13500L);
        assertThat(result.paymentMethod()).isEqualTo("UPI");
        // Ambiguous numeric date 04/05/2026 should trigger explicit date warning
        assertThat(result.warningsJson()).contains("ambiguous");
    }

    @Test
    void flagsArithmeticMismatchAndZeroDecimalCurrency() {
        String jpyReceipt = """
                TOKYO CAFE
                2026-12-15 14:20
                Subtotal: ¥1000
                Tax: ¥100
                Total: ¥1500
                """;
        var result = normalizer.normalize(jpyReceipt);
        assertThat(result.currencyCode()).isEqualTo("JPY");
        assertThat(result.totalAmountMinor()).isEqualTo(1500L);
        assertThat(result.warningsJson()).contains("Arithmetic mismatch");
    }

    @Test
    void unconfiguredProviderMarksRecordBlockedWithoutFakingExtraction() {
        ReceiptOcrService service = new ReceiptOcrService(
                repository,
                attachmentService,
                accountRepository,
                transactionService,
                new UnconfiguredReceiptOcrProvider("unconfigured"),
                normalizer,
                Runnable::run,
                10485760L);

        byte[] pngHeader = new byte[]{(byte) 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A, 1, 2};
        MockMultipartFile file = new MockMultipartFile("file", "receipt.png", "image/png", pngHeader);
        AttachmentResponse att = new AttachmentResponse(
                "att-1", null, "acc-1", "receipt.png", "image/png", pngHeader.length, "0".repeat(64), Instant.now());

        when(attachmentService.upload(eq("u1"), eq(null), eq("acc-1"), any())).thenReturn(att);
        when(attachmentService.download("u1", "att-1"))
                .thenReturn(new AttachmentService.AttachmentContent(att, pngHeader));
        when(repository.findByOwnerIdAndAttachmentId("u1", "att-1")).thenReturn(Optional.empty());
        when(repository.saveAndFlush(any(ReceiptOcrRecordEntity.class))).thenAnswer(inv -> {
            ReceiptOcrRecordEntity e = inv.getArgument(0);
            when(repository.findByIdAndOwnerId(e.getId(), "u1")).thenReturn(Optional.of(e));
            return e;
        });

        ReceiptOcrRecordResponse response = service.registerFromUpload("u1", "acc-1", "k1", file);
        assertThat(response.ocrStatus()).isEqualTo("blocked");
        assertThat(response.errorCode()).isEqualTo("OCR_PROVIDER_NOT_CONFIGURED");
        assertThat(response.totalAmountMinor()).isNull();
        assertThat(response.confirmedTransactionId()).isNull();
    }

    @Test
    void configuredProviderExtractsAndRequiresExplicitConfirmOnlyOnce() {
        ReceiptOcrProvider fakeProvider = new ReceiptOcrProvider() {
            @Override public String providerName() { return "test-ocr"; }
            @Override public boolean isConfigured() { return true; }
            @Override public List<String> supportedContentTypes() { return List.of("text/plain", "image/png"); }
            @Override public OcrProviderResult extractText(String fileName, String contentType, byte[] content) {
                return new OcrProviderResult("test-ocr", new String(content, StandardCharsets.UTF_8), "{\"engine\":\"test\"}");
            }
        };

        ReceiptOcrService service = new ReceiptOcrService(
                repository, attachmentService, accountRepository, transactionService,
                fakeProvider, normalizer, null, 10485760L);

        byte[] receiptBytes = "CAFE TEST\n2026-12-20\nTotal: USD 25.50\nVISA".getBytes(StandardCharsets.UTF_8);
        AttachmentResponse att = new AttachmentResponse(
                "att-2", null, "acc-1", "r.txt", "text/plain", receiptBytes.length, "0".repeat(64), Instant.now());

        when(accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull("acc-1", "u1"))
                .thenReturn(Optional.of(mock(AccountEntity.class)));
        when(attachmentService.download("u1", "att-2"))
                .thenReturn(new AttachmentService.AttachmentContent(att, receiptBytes));
        when(repository.findByOwnerIdAndAttachmentId("u1", "att-2")).thenReturn(Optional.empty());
        when(repository.saveAndFlush(any(ReceiptOcrRecordEntity.class))).thenAnswer(inv -> {
            ReceiptOcrRecordEntity saved = inv.getArgument(0);
            when(repository.findByIdAndOwnerId(saved.getId(), "u1")).thenReturn(Optional.of(saved));
            return saved;
        });

        ReceiptOcrRecordResponse processed = service.registerFromAttachment("u1", "att-2", "acc-1", null);
        assertThat(processed.ocrStatus()).isEqualTo("completed");
        assertThat(processed.reviewStatus()).isEqualTo("unreviewed");
        assertThat(processed.totalAmountMinor()).isEqualTo(2550L);
        assertThat(processed.currencyCode()).isEqualTo("USD");

        // User edits merchant before confirming
        service.review("u1", processed.id(), new ReviewReceiptOcrRequest(
                "acc-1", "Cafe Test Edited", "2026-12-20", "USD", 2550L, null, null, null, "VISA", null, false));

        when(transactionService.createWithId(eq("u1"), anyString(), any(CreateTransactionRequest.class)))
                .thenReturn(new TransactionResponse(
                        "tx-100", "acc-1", null, null, TransactionType.EXPENSE, 2550L, "USD",
                        Instant.now(), LocalDate.of(2026, 12, 20), "UTC", "Cafe Test Edited",
                        "Cafe Test Edited", "VISA", "OCR:ocr-1", TransactionStatus.COMPLETED, null,
                        false, Instant.now(), Instant.now()));

        ConfirmReceiptOcrRequest confirmReq = new ConfirmReceiptOcrRequest(
                "acc-1", null, 2550L, "USD", LocalDate.of(2026, 12, 20), "UTC",
                "Cafe Test Edited", "VISA", "Coffee", null);

        ReceiptOcrRecordResponse confirmed = service.confirmAndCreateTransaction("u1", processed.id(), confirmReq);
        assertThat(confirmed.reviewStatus()).isEqualTo("confirmed");
        assertThat(confirmed.confirmedTransactionId()).isEqualTo("tx-100");
        verify(transactionService, times(1)).createWithId(eq("u1"), anyString(), any());

        // Second confirm must fail with ConflictException (duplicate prevention)
        assertThatThrownBy(() -> service.confirmAndCreateTransaction("u1", processed.id(), confirmReq))
                .isInstanceOf(ConflictException.class);
    }
}
