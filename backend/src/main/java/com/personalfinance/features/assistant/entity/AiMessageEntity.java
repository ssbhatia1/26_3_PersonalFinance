package com.personalfinance.features.assistant.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.Table;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

import java.time.Instant;
import java.time.LocalDate;

@Entity
@Table(name = "ai_messages")
public class AiMessageEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;

    @Column(name = "conversation_id", nullable = false, length = 128, updatable = false)
    private String conversationId;

    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;

    @Column(name = "role", nullable = false, length = 16)
    private String role;

    @Column(name = "content_text", nullable = false, columnDefinition = "TEXT")
    private String contentText;

    @Column(name = "intent", length = 64)
    private String intent;

    @Column(name = "period_start")
    private LocalDate periodStart;

    @Column(name = "period_end")
    private LocalDate periodEnd;

    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "currency_filter", length = 3, columnDefinition = "char(3)")
    private String currencyFilter;

    @Column(name = "provider_name", nullable = false, length = 64)
    private String providerName;

    @Column(name = "provider_status", nullable = false, length = 32)
    private String providerStatus;

    @Column(name = "grounded_facts_json", columnDefinition = "TEXT")
    private String groundedFactsJson;

    @Column(name = "disclaimers_json", columnDefinition = "TEXT")
    private String disclaimersJson;

    @Column(name = "prompt_tokens", nullable = false)
    private int promptTokens;

    @Column(name = "completion_tokens", nullable = false)
    private int completionTokens;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    protected AiMessageEntity() { }

    public AiMessageEntity(
            String id,
            String conversationId,
            String ownerId,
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
            int completionTokens) {
        this.id = id;
        this.conversationId = conversationId;
        this.ownerId = ownerId;
        this.role = role;
        this.contentText = contentText;
        this.intent = intent;
        this.periodStart = periodStart;
        this.periodEnd = periodEnd;
        this.currencyFilter = currencyFilter;
        this.providerName = providerName;
        this.providerStatus = providerStatus;
        this.groundedFactsJson = groundedFactsJson;
        this.disclaimersJson = disclaimersJson;
        this.promptTokens = Math.max(0, promptTokens);
        this.completionTokens = Math.max(0, completionTokens);
    }

    @PrePersist
    void beforeInsert() {
        if (createdAt == null) createdAt = Instant.now();
    }

    public String getId() { return id; }
    public String getConversationId() { return conversationId; }
    public String getOwnerId() { return ownerId; }
    public String getRole() { return role; }
    public String getContentText() { return contentText; }
    public String getIntent() { return intent; }
    public LocalDate getPeriodStart() { return periodStart; }
    public LocalDate getPeriodEnd() { return periodEnd; }
    public String getCurrencyFilter() { return currencyFilter; }
    public String getProviderName() { return providerName; }
    public String getProviderStatus() { return providerStatus; }
    public String getGroundedFactsJson() { return groundedFactsJson; }
    public String getDisclaimersJson() { return disclaimersJson; }
    public int getPromptTokens() { return promptTokens; }
    public int getCompletionTokens() { return completionTokens; }
    public Instant getCreatedAt() { return createdAt; }
}
