package com.personalfinance.features.assistant.provider;

/**
 * Provider-independent abstraction for external LLM narrative synthesis.
 * Never receives credentials, tokens, or unowned data.
 */
public interface AiProvider {
    String providerName();
    String modelName();
    boolean isConfigured();
    AiProviderResponse synthesize(String systemGuidance, String sanitizedUserQuestion, String minimizedFactsJson);
}
