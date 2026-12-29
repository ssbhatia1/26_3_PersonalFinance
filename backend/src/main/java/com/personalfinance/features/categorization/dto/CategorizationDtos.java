package com.personalfinance.features.categorization.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

import java.util.List;

public final class CategorizationDtos {
    private CategorizationDtos() {}

    public record SuggestRequest(
            @Size(max = 200) String merchant,
            @Size(max = 500) String description,
            @Size(max = 160) String referenceNumber
    ) {}

    public record Suggestion(
            String categoryId,
            String categoryName,
            double confidence,
            String reason,
            boolean requiresConfirmation
    ) {}

    public record SuggestResponse(
            List<Suggestion> suggestions,
            boolean anyMutationPerformed
    ) {}
}
