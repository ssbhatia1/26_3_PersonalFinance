package com.personalfinance.features.assistant.provider;

public record AiProviderResponse(
        String providerName,
        String contentText,
        int promptTokens,
        int completionTokens
) { }
