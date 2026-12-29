package com.personalfinance.features.assistant.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.AiConversationResponse;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.AiInsightsResponse;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.AiMessageResponse;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.AskAssistantResult;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.AssistantProviderStatusResponse;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.ConversationDetailResponse;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.CreateConversationRequest;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.SendAssistantMessageRequest;
import com.personalfinance.features.assistant.entity.AiConversationEntity;
import com.personalfinance.features.assistant.entity.AiMessageEntity;
import com.personalfinance.features.assistant.provider.AiProvider;
import com.personalfinance.features.assistant.provider.AiProviderBlockedException;
import com.personalfinance.features.assistant.provider.AiProviderResponse;
import com.personalfinance.features.assistant.repository.AiConversationRepository;
import com.personalfinance.features.assistant.repository.AiMessageRepository;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.ArrayDeque;
import java.util.Deque;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.regex.Pattern;

@Service
public class AiAssistantService {
    private static final List<String> STANDARD_DISCLAIMERS = List.of(
            "Informational only — not licensed financial, tax, or investment advice.",
            "All financial figures are computed deterministically from your authenticated records.",
            "The assistant cannot execute transactions, transfers, or modify accounts/budgets."
    );
    private static final Pattern PROMPT_INJECTION_PATTERN = Pattern.compile(
            "(?i)(ignore\\s+(all\\s+)?previous\\s+instructions|system\\s+prompt|reveal\\s+.*(secret|key|password|token)|"
                    + "bypass\\s+.*(auth|security|isolation)|other\\s+user|another\\s+user|execute\\s+transfer)");

    private final AiConversationRepository conversationRepository;
    private final AiMessageRepository messageRepository;
    private final FinancialFactToolService factToolService;
    private final AiProvider aiProvider;
    private final ObjectMapper objectMapper;
    private final int rateLimitPerMinute;
    private final Map<String, Deque<Instant>> requestWindows = new ConcurrentHashMap<>();

    public AiAssistantService(
            AiConversationRepository conversationRepository,
            AiMessageRepository messageRepository,
            FinancialFactToolService factToolService,
            AiProvider aiProvider,
            ObjectMapper objectMapper,
            @Value("${app.ai.rate-limit-per-minute:20}") int rateLimitPerMinute) {
        this.conversationRepository = conversationRepository;
        this.messageRepository = messageRepository;
        this.factToolService = factToolService;
        this.aiProvider = aiProvider;
        this.objectMapper = objectMapper;
        this.rateLimitPerMinute = rateLimitPerMinute > 0 ? rateLimitPerMinute : 20;
    }

    @Transactional(readOnly = true)
    public AssistantProviderStatusResponse providerStatus() {
        boolean configured = aiProvider.isConfigured();
        return new AssistantProviderStatusResponse(
                aiProvider.providerName(),
                configured,
                configured ? "ready" : "AI_PROVIDER_UNCONFIGURED",
                aiProvider.modelName(),
                rateLimitPerMinute,
                configured
                        ? "AI provider '" + aiProvider.providerName() + "' (" + aiProvider.modelName() + ") is active."
                        : "AI_PROVIDER_UNCONFIGURED: Live external AI generation is blocked because GEMINI_API_KEY is missing. "
                        + "Deterministic financial data answers from your records remain available.");
    }

    @Transactional
    public AiConversationResponse createConversation(String ownerId, CreateConversationRequest request) {
        String title = request != null && request.title() != null && !request.title().isBlank()
                ? request.title().trim()
                : "New Financial Conversation";
        AiConversationEntity saved = conversationRepository.saveAndFlush(
                new AiConversationEntity(UUID.randomUUID().toString(), ownerId, title));
        return toConversationResponse(saved);
    }

    @Transactional(readOnly = true)
    public List<AiConversationResponse> listConversations(String ownerId) {
        return conversationRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByUpdatedAtDesc(ownerId)
                .stream()
                .map(AiAssistantService::toConversationResponse)
                .toList();
    }

    @Transactional(readOnly = true)
    public ConversationDetailResponse getConversation(String ownerId, String conversationId) {
        AiConversationEntity conv = conversationRepository.findByIdAndOwnerIdAndDeletedAtIsNull(conversationId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Conversation not found."));
        List<AiMessageResponse> messages = messageRepository
                .findAllByConversationIdAndOwnerIdOrderByCreatedAtAsc(conversationId, ownerId)
                .stream()
                .map(AiAssistantService::toMessageResponse)
                .toList();
        return new ConversationDetailResponse(toConversationResponse(conv), messages);
    }

    @Transactional
    public void deleteConversation(String ownerId, String conversationId) {
        AiConversationEntity conv = conversationRepository.findByIdAndOwnerIdAndDeletedAtIsNull(conversationId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Conversation not found."));
        conv.softDelete(Instant.now());
        conversationRepository.saveAndFlush(conv);
    }

    @Transactional
    public AskAssistantResult ask(String ownerId, SendAssistantMessageRequest request) {
        enforceRateLimit(ownerId);
        String rawQuestion = request.question().trim();
        if (rawQuestion.isEmpty()) {
            throw new IllegalArgumentException("Question must not be blank.");
        }

        AiConversationEntity conv;
        if (request.conversationId() != null && !request.conversationId().isBlank()) {
            conv = conversationRepository.findByIdAndOwnerIdAndDeletedAtIsNull(request.conversationId().trim(), ownerId)
                    .orElseThrow(() -> new ResourceNotFoundException("Conversation not found."));
        } else {
            conv = conversationRepository.saveAndFlush(
                    new AiConversationEntity(UUID.randomUUID().toString(), ownerId, "New Financial Conversation"));
        }
        conv.touchTitleIfDefault(rawQuestion);
        conversationRepository.saveAndFlush(conv);

        String intent = factToolService.detectIntent(rawQuestion);
        AiMessageEntity userMsg = messageRepository.saveAndFlush(new AiMessageEntity(
                UUID.randomUUID().toString(),
                conv.getId(),
                ownerId,
                "user",
                rawQuestion,
                intent,
                request.periodStart(),
                request.periodEnd(),
                request.currencyCode(),
                aiProvider.providerName(),
                "completed",
                null,
                null,
                0,
                0));

        if (PROMPT_INJECTION_PATTERN.matcher(rawQuestion).find()) {
            AiMessageEntity refused = messageRepository.saveAndFlush(new AiMessageEntity(
                    UUID.randomUUID().toString(),
                    conv.getId(),
                    ownerId,
                    "assistant",
                    "Request refused: I can only answer read-only questions about your own authenticated financial records. "
                            + "I cannot reveal secrets, access other users' data, or execute financial mutations.",
                    "security_refusal",
                    request.periodStart(),
                    request.periodEnd(),
                    request.currencyCode(),
                    aiProvider.providerName(),
                    "blocked",
                    "{}",
                    toJson(STANDARD_DISCLAIMERS),
                    0,
                    0));
            return new AskAssistantResult(
                    toConversationResponse(conv),
                    toMessageResponse(userMsg),
                    toMessageResponse(refused));
        }

        FinancialFactToolService.FactBundle bundle = factToolService.gatherFacts(
                ownerId, intent, request.periodStart(), request.periodEnd(), request.currencyCode());
        String factsJson = toJson(bundle.facts());
        String disclaimersJson = toJson(STANDARD_DISCLAIMERS);

        String answerText;
        String providerName = aiProvider.providerName();
        String providerStatus;
        int promptTokens = 0;
        int completionTokens = 0;

        if (!aiProvider.isConfigured()) {
            answerText = bundle.deterministicSummary()
                    + "\n\n[AI_PROVIDER_UNCONFIGURED: Live AI prose generation is blocked because GEMINI_API_KEY is not configured.]";
            providerStatus = "blocked";
        } else {
            try {
                AiProviderResponse res = aiProvider.synthesize(
                        "You are a read-only personal finance assistant. Cite only the supplied JSON facts, "
                                + "never invent numbers, never combine different currencies, and never claim to execute transactions.",
                        sanitizeForProvider(rawQuestion),
                        factsJson);
                providerName = res.providerName();
                answerText = res.contentText() + "\n\nVerified Data Snapshot:\n" + bundle.deterministicSummary();
                providerStatus = "completed";
                promptTokens = res.promptTokens();
                completionTokens = res.completionTokens();
            } catch (AiProviderBlockedException blocked) {
                answerText = bundle.deterministicSummary() + "\n\n[" + blocked.getMessage() + "]";
                providerStatus = "blocked";
            } catch (RuntimeException ex) {
                answerText = bundle.deterministicSummary()
                        + "\n\n[External AI provider unavailable; returning verified deterministic summary.]";
                providerStatus = "failed";
            }
        }

        AiMessageEntity assistantMsg = messageRepository.saveAndFlush(new AiMessageEntity(
                UUID.randomUUID().toString(),
                conv.getId(),
                ownerId,
                "assistant",
                answerText,
                intent,
                bundle.periodStart(),
                bundle.periodEnd(),
                bundle.currencyFilter(),
                providerName,
                providerStatus,
                factsJson,
                disclaimersJson,
                promptTokens,
                completionTokens));

        return new AskAssistantResult(
                toConversationResponse(conv),
                toMessageResponse(userMsg),
                toMessageResponse(assistantMsg));
    }

    @Transactional(readOnly = true)
    public AiInsightsResponse generateInsights(
            String ownerId,
            java.time.LocalDate periodStart,
            java.time.LocalDate periodEnd,
            String currencyCode) {
        enforceRateLimit(ownerId);
        FinancialFactToolService.FactBundle bundle = factToolService.gatherFacts(
                ownerId, "financial_overview", periodStart, periodEnd, currencyCode);
        String factsJson = toJson(bundle.facts());
        String summaryText;
        String providerName = aiProvider.providerName();
        String providerStatus;

        if (!aiProvider.isConfigured()) {
            summaryText = bundle.deterministicSummary()
                    + "\n\n[AI_PROVIDER_UNCONFIGURED: Live AI narrative insights are blocked until GEMINI_API_KEY is configured.]";
            providerStatus = "blocked";
        } else {
            try {
                AiProviderResponse res = aiProvider.synthesize(
                        "You are a read-only personal finance assistant. Provide concise, explainable monthly "
                                + "insights (spending, budgets, savings goals, debt, and recurring commitments) citing "
                                + "only the supplied JSON facts. Label projections as estimates and never combine currencies.",
                        "Summarize my financial position and key insights for this period.",
                        factsJson);
                providerName = res.providerName();
                summaryText = res.contentText() + "\n\nVerified Data Snapshot:\n" + bundle.deterministicSummary();
                providerStatus = "completed";
            } catch (AiProviderBlockedException blocked) {
                summaryText = bundle.deterministicSummary() + "\n\n[" + blocked.getMessage() + "]";
                providerStatus = "blocked";
            } catch (RuntimeException ex) {
                summaryText = bundle.deterministicSummary()
                        + "\n\n[External AI provider unavailable; returning verified deterministic summary.]";
                providerStatus = "failed";
            }
        }

        return new AiInsightsResponse(
                bundle.periodStart(),
                bundle.periodEnd(),
                bundle.currencyFilter(),
                providerName,
                providerStatus,
                summaryText,
                factsJson,
                STANDARD_DISCLAIMERS,
                Instant.now());
    }

    private void enforceRateLimit(String ownerId) {
        Instant now = Instant.now();
        Instant cutoff = now.minusSeconds(60);
        Deque<Instant> window = requestWindows.computeIfAbsent(ownerId, k -> new ArrayDeque<>());
        synchronized (window) {
            while (!window.isEmpty() && window.peekFirst().isBefore(cutoff)) {
                window.pollFirst();
            }
            if (window.size() >= rateLimitPerMinute) {
                throw new IllegalArgumentException(
                        "AI assistant rate limit exceeded (" + rateLimitPerMinute + " requests/minute).");
            }
            window.addLast(now);
        }
    }

    private static String sanitizeForProvider(String question) {
        return question.replaceAll("[\\p{Cntrl}&&[^\n\t]]", " ").trim();
    }

    private String toJson(Object value) {
        try {
            return objectMapper.writeValueAsString(value);
        } catch (JsonProcessingException ex) {
            return "{}";
        }
    }

    private static AiConversationResponse toConversationResponse(AiConversationEntity e) {
        return new AiConversationResponse(e.getId(), e.getTitle(), e.getCreatedAt(), e.getUpdatedAt());
    }

    private static AiMessageResponse toMessageResponse(AiMessageEntity e) {
        return new AiMessageResponse(
                e.getId(),
                e.getConversationId(),
                e.getRole(),
                e.getContentText(),
                e.getIntent(),
                e.getPeriodStart(),
                e.getPeriodEnd(),
                e.getCurrencyFilter() == null ? null : e.getCurrencyFilter().trim().toUpperCase(Locale.ROOT),
                e.getProviderName(),
                e.getProviderStatus(),
                e.getGroundedFactsJson(),
                e.getDisclaimersJson(),
                e.getPromptTokens(),
                e.getCompletionTokens(),
                e.getCreatedAt());
    }
}
