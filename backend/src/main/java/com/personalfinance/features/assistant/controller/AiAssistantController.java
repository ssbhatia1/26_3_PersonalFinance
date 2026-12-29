package com.personalfinance.features.assistant.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.AiConversationResponse;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.AiInsightsResponse;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.AskAssistantResult;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.AssistantProviderStatusResponse;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.ConversationDetailResponse;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.CreateConversationRequest;
import com.personalfinance.features.assistant.dto.AiAssistantDtos.SendAssistantMessageRequest;
import com.personalfinance.features.assistant.service.AiAssistantService;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.LocalDate;
import java.util.List;

@RestController
@RequestMapping("/api/v1/assistant")
@SecurityRequirement(name = "bearerAuth")
public class AiAssistantController {
    private final AiAssistantService service;
    private final CurrentUserContext currentUserContext;

    public AiAssistantController(AiAssistantService service, CurrentUserContext currentUserContext) {
        this.service = service;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping("/provider-status")
    public ApiResponse<AssistantProviderStatusResponse> providerStatus() {
        return ApiResponse.ok("Assistant provider status retrieved", service.providerStatus());
    }

    @PostMapping("/conversations")
    public ResponseEntity<ApiResponse<AiConversationResponse>> createConversation(
            @RequestBody(required = false) CreateConversationRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse.ok(
                "Conversation created",
                service.createConversation(currentUserContext.requireCurrentPrincipalName(), request)));
    }

    @GetMapping("/conversations")
    public ApiResponse<List<AiConversationResponse>> listConversations() {
        return ApiResponse.ok(
                "Conversations retrieved",
                service.listConversations(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/conversations/{id}")
    public ApiResponse<ConversationDetailResponse> getConversation(@PathVariable String id) {
        return ApiResponse.ok(
                "Conversation loaded",
                service.getConversation(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @DeleteMapping("/conversations/{id}")
    public ApiResponse<Void> deleteConversation(@PathVariable String id) {
        service.deleteConversation(currentUserContext.requireCurrentPrincipalName(), id);
        return ApiResponse.ok("Conversation deleted", null);
    }

    @PostMapping("/messages")
    public ApiResponse<AskAssistantResult> sendMessage(@Valid @RequestBody SendAssistantMessageRequest request) {
        return ApiResponse.ok(
                "Assistant response generated",
                service.ask(currentUserContext.requireCurrentPrincipalName(), request));
    }

    @GetMapping("/insights")
    public ApiResponse<AiInsightsResponse> insights(
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate periodStart,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate periodEnd,
            @RequestParam(required = false) String currencyCode) {
        return ApiResponse.ok(
                "Financial insights generated",
                service.generateInsights(
                        currentUserContext.requireCurrentPrincipalName(),
                        periodStart,
                        periodEnd,
                        currencyCode));
    }
}
