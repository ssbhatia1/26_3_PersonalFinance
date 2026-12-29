package com.personalfinance.features.receiptocr.provider;

import java.util.List;

/**
 * Provider-independent contract for Receipt OCR engines.
 */
public interface ReceiptOcrProvider {
    String providerName();
    boolean isConfigured();
    List<String> supportedContentTypes();
    OcrProviderResult extractText(String fileName, String contentType, byte[] content);
}
