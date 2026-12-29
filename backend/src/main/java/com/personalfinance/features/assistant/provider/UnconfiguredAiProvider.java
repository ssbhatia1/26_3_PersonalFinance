package com.personalfinance.features.assistant.provider;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

/**
 * Fail-closed AI provider active when no external AI provider/API key is configured.
 * Never simulates or fabricates LLM output.
 */
@Component
public class UnconfiguredAiProvider implements AiProvider {
    private final String providerName;
    private final String modelName;
    private final String apiKey;

    public UnconfiguredAiProvider(
            @Value("${app.ai.provider:unconfigured}") String providerName,
            @Value("${app.ai.model:}") String modelName,
            @Value("${app.ai.api-key:}") String apiKey) {
        this.providerName = providerName == null || providerName.isBlank() ? "unconfigured" : providerName.trim();
        this.modelName = modelName == null ? "" : modelName.trim();
        this.apiKey = apiKey == null ? "" : apiKey.trim();
    }

    @Override
    public String providerName() {
        return providerName;
    }

    @Override
    public String modelName() {
        return modelName;
    }

    @Override
    public boolean isConfigured() {
        return false;
    }

    @Override
    public AiProviderResponse synthesize(
            String systemGuidance,
            String sanitizedUserQuestion,
            String minimizedFactsJson) {
        boolean hasKey = !apiKey.isEmpty();
        throw new AiProviderBlockedException(
                "AI_PROVIDER_NOT_CONFIGURED",
                hasKey
                        ? "AI provider '" + providerName + "' has an API key set, but no remote adapter is wired."
                        : "Live AI natural-language generation is BLOCKED: no external AI provider or API key is configured. "
                        + "Returning deterministic factual summary calculated directly from your verified financial records.");
    }
}
