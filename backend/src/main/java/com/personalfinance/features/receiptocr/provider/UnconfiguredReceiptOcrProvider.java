package com.personalfinance.features.receiptocr.provider;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.util.List;

/**
 * Honest fail-closed OCR provider used when no live OCR backend/API key is configured.
 * Never fabricates receipt extraction data.
 */
@Component
public class UnconfiguredReceiptOcrProvider implements ReceiptOcrProvider {
    private static final List<String> SUPPORTED = List.of(
            "image/jpeg",
            "image/png",
            "application/pdf",
            "text/plain"
    );

    private final String configuredProvider;

    public UnconfiguredReceiptOcrProvider(
            @Value("${app.ocr.provider:unconfigured}") String configuredProvider) {
        this.configuredProvider = configuredProvider == null ? "unconfigured" : configuredProvider.trim();
    }

    @Override
    public String providerName() {
        return configuredProvider.isEmpty() ? "unconfigured" : configuredProvider;
    }

    @Override
    public boolean isConfigured() {
        return false;
    }

    @Override
    public List<String> supportedContentTypes() {
        return SUPPORTED;
    }

    @Override
    public OcrProviderResult extractText(String fileName, String contentType, byte[] content) {
        if (contentType == null || !SUPPORTED.contains(contentType)) {
            throw new IllegalArgumentException("Unsupported receipt content type for OCR: " + contentType);
        }
        throw new OcrProviderBlockedException(
                "OCR_PROVIDER_NOT_CONFIGURED",
                "Live OCR extraction is BLOCKED: no external OCR provider or API key is configured "
                        + "(app.ocr.provider=" + providerName() + "). Review and enter fields manually or configure a provider.");
    }
}
