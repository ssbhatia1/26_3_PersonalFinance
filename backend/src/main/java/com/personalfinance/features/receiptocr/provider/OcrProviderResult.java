package com.personalfinance.features.receiptocr.provider;

public record OcrProviderResult(
        String providerName,
        String rawText,
        String rawPayloadJson
) { }
