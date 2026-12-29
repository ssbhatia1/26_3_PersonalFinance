package com.personalfinance.features.assistant.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

public final class AiAssistantDtos {
    private AiAssistantDtos() { }

    public record CreateConversationRequest(@Size(max = 160) String title) { }

    public record SendAssistantMessageRequest(
            @Size(max = 128) String conversationId,
            @NotBlank @Size(max = 2000) String question,
            LocalDate periodStart,
            LocalDate periodEnd,
            @Pattern(regexp = "^[A-Z]{3}$", message = "Currency filter must be a 3-letter ISO code")
            String currencyCode
    ) { }

    public record AssistantProviderStatusResponse(
            String providerName,
            boolean configured,
            String status,
            String modelName,
            int rateLimitPerMinute,
            String notice
    ) { }

    public record AiConversationResponse(
            String id,
            String title,
            Instant createdAt,
            Instant updatedAt
    ) { }

    public record AiMessageResponse(
            String id,
            String conversationId,
            String role,
            String contentText,
            String intent,
            LocalDate periodStart,
            LocalDate periodEnd,
            String currencyFilter,
            String providerName,
            String providerStatus,
            String groundedFactsJson,
            String disclaimersJson,
            int promptTokens,
            int completionTokens,
            Instant createdAt
    ) { }

    public record AskAssistantResult(
            AiConversationResponse conversation,
            AiMessageResponse userMessage,
            AiMessageResponse assistantMessage
    ) { }

    public record ConversationDetailResponse(
            AiConversationResponse conversation,
            List<AiMessageResponse> messages
    ) { }

    public record AiInsightsResponse(
            LocalDate periodStart,
            LocalDate periodEnd,
            String currencyFilter,
            String providerName,
            String providerStatus,
            String summaryText,
            String groundedFactsJson,
            List<String> disclaimers,
            Instant generatedAtUtc
    ) { }
}
